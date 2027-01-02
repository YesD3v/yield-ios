// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import AVFoundation
import Observation
import UIKit

/// Device Sync: devices of the same person that are attached to each other keep their library and their look alike, and can control what the other
/// one plays. All of it goes from one to the other in their own network (`Wire`); there's no server. Whoever is away gets what changed when they
/// meet again (`Ledger`). The desktop's `sync.rs` and Android's `Sync.kt` do the same; the desktop's says what they tell each other.
@MainActor let sync = Sync()
@MainActor @Observable final class Sync {
    /// A switch that's the same on both: on or off, and since when.
    struct Switch: Hashable {
        var on = false, since: Int64 = 0
        init(_ on: Bool, _ since: Int64) { self.on = on; self.since = since }
        init(_ j: Json) { self.init(j[0].bool ?? false, j[1].long ?? 0) }
        var json: Json { .array([.bool(on), .whole(since)]) }
        func newer(_ j: Json) -> Switch { let n = Switch(j); return n.since > since ? n : self }
    }
    /// `got`: up to where this one has the other one's ledger (its library, its look), and `epoch`: which ledger that was.
    struct Device: Hashable, Identifiable {
        var key: String, id = "", name = "", system = "", library = Switch(false, 0), remote = Switch(false, 0), look = Switch(false, 0), got: [Int64] = [0, 0], epoch = "", at = ""
        let called: String, pair: Data
        init?(key: String, id: String = "", name: String = "", system: String = "") {
            guard let d = Seal.bytes(key), d.count == 32 else { return nil }
            self.key = key; self.id = id; self.name = name; self.system = system
            pair = d
            called = Wire.name(of: d)
        }
        init?(_ j: Json) {
            self.init(key: j["key"].str ?? "", id: j["id"].str ?? "", name: j["name"].str ?? "", system: j["system"].str ?? "")
            library = Switch(j["library"]); remote = Switch(j["remote"]); look = Switch(j["look"])
            got = [j["got"][0].long ?? 0, j["got"][1].long ?? 0]
            epoch = j["epoch"].str ?? ""
            at = j["at"].str ?? ""
        }
        func on(_ g: Int) -> Bool { g == 1 ? look.on : library.on }
        var switches: Json { obj(["library": library.json, "remote": remote.json, "look": look.json]) }
        var json: Json { switches.with(obj(["key": key, "id": id, "name": name, "system": system, "got": got, "epoch": epoch, "at": at])) }
        mutating func take(switches j: Json) { library = library.newer(j["library"]); remote = remote.newer(j["remote"]); look = look.newer(j["look"]) }
    }
    /// What's on somewhere else. `at`: where the song was when that was said (`since`).
    struct Now {
        var song: Track?, cover: String?, liked = false, playing = false, length = 0.0, volume = 0.0, shuffle = 0, repeats = 0, queue: [Next] = [], lists: [(id: String, name: String)] = [], at = 0.0, speed = 1.0, since = Date()
        func position(_ d: Date) -> Double { let p = at + (playing ? d.timeIntervalSince(since) * speed : 0); return length > 0 ? p.clamped(0, length) : max(p, 0) }
    }
    struct Next: Identifiable { let song: Track, queued: Bool, at: Int; var id: String { "\(queued ? "q" : "l")\(at) \(song.key)" } }

    enum Step { case rest, picked(Nearby.Who), met(Nearby.Who, String), asked(Nearby.Who, String), failed(String) }

    private(set) var devices: [Device] = []
    /// Who's there right now.
    private(set) var up = Set<String>()
    /// What's on there.
    private(set) var there: [String: Now] = [:]
    /// The device that's controlled from here: the whole app shows what's on there, and what's tapped happens there (`Stage`).
    private(set) var driving: String?
    /// Goes up whenever that one is somewhere else in its song.
    private(set) var jumps = 0
    private(set) var step = Step.rest
    private(set) var near: [Nearby.Device] = []
    /// Somebody removed very much at once: that's asked about first. (By whom, and what.)
    private(set) var held: (from: String, all: [Change])?

    private struct Up { var greeted = false, sent: [Int64] = [0, 0], new = false, theirs = Set<String>(), said = 0, at: (Double, Date, Bool)? }
    @ObservationIgnored private var ups: [String: Up] = [:]
    @ObservationIgnored private var id = ""
    @ObservationIgnored private var left: [Device] = []
    @ObservationIgnored private var cleared = ""
    @ObservationIgnored private var ledger = Ledger()
    @ObservationIgnored private var wire: Wire?
    @ObservationIgnored private var talks: [Nearby.Talk] = []
    @ObservationIgnored private var key: Data?
    @ObservationIgnored private var number = 0
    @ObservationIgnored private var page = false
    private var isOn: Bool { !devices.isEmpty }
    /// The ones that can be controlled, and are there.
    var players: [Device] { devices.filter { $0.remote.on && up.contains($0.called) } }

    // MARK: - everything by its name

    private static let VISUAL = ["Look", "LookColorMode", "LookColor", "LightMode", "BackdropTint", "BackdropBrightness", "BackdropMode", "BackdropColor1", "BackdropColor2", "BackdropMotion", "HomeVisual", "PlayingMark", "ThemeId", "OwnThemes", "PhoneCover", "PlayLook",
        "MixDots", "MixDynamic", "MixNames", "ListDots", "ListDynamic", "ListNames", "GenreDots", "GenreIcons", "GenreNames", "GenreDynamic", "ServiceCorner", "PhoneButtons"]
    private static func mark(_ s: String) -> Int64 { s.utf8.reduce(Int64(7)) { $0 &* 31 &+ Int64($1) } | 1 }
    private static func look(_ s: Settings) -> [(String, Json)] {
        let all = s.json
        return VISUAL.compactMap { k in all[k].there.map { ("look/\(k)", $0) } } + all["CinemaLyrics"].map.filter { !$0.value.isNull }.map { ("look/CinemaLyrics/\($0.key)", $0.value) }
    }
    private static func cover(_ p: Playlist) -> Json {
        obj(["Id": p.id, "Name": p.name, "Description": p.about, "Author": p.author, "CoverPath": p.coverPath.flatMap { Covers.isDrawn($0) ? $0 : nil }, "CoverUrl": p.coverUrl, "Created": p.created])
    }
    private static func shared(_ all: [Track]) -> [Track] { all.filter { $0.localPath == nil } }

    /// All there is, and what each thing looks like. What's only a file on this phone isn't in it.
    private func all() -> [(String, Int64)] {
        let s = app.set
        var out: [(String, Int64)] = [], met = Set<String>()
        func put(_ k: String, _ h: Int64) { if met.insert(k).inserted { out.append((k, h)) } }
        for t in Sync.shared(app.liked) { put("like/\(t.key)", 1) }
        for p in app.playlists {
            put("list/\(p.id)", Sync.mark(Sync.cover(p).written))
            let keys = Sync.shared(p.tracks).map(\.key)
            put("order/\(p.id)", Sync.mark(keys.joined(separator: "\n")))
            for k in keys { put("in/\(p.id)/\(k)", 1) }
        }
        put("lists", Sync.mark(app.playlists.map(\.id).joined(separator: "\n")))
        for c in s.collections { put("saved/\(c.id)", 1) }
        for (k, l) in app.imported where !l.isEmpty { put("tracks/\(k)", 1 + Int64(l.count)) }
        for a in s.hidden { put("away/\(a)", 1) }
        put("pinned", Sync.mark(s.pinned.joined(separator: "\n")))
        for a in news.artists where a.chosen { put("follow/\(a.id)", 1) }
        for e in Not.entries { put("not/\(e.called)", 1) }
        for (k, p) in deck.prefsJson.map where !k.hasPrefix("file:") { put("song/\(k)", Sync.mark(p.written)) }
        for (k, v) in Yt.all.picked { put("pick/\(k)", Sync.mark(v)) }
        if !cleared.isEmpty { put("cleared", Sync.mark(cleared)) }
        for (k, v) in s.taste.json.map where !v.isNull { put("taste/\(k)", Sync.mark(v.written)) }
        for (k, v) in Sync.look(s) { put(k, Sync.mark(v.written)) }
        return out
    }

    /// What these look like in full, to send them.
    private func values(_ keys: Set<String>) -> [String: Json] {
        var out: [String: Json] = [:]
        func put(_ k: String, _ v: () -> Json) { if keys.contains(k) { out[k] = v() } }
        let s = app.set
        for t in app.liked { put("like/\(t.key)") { t.json } }
        for p in app.playlists {
            put("list/\(p.id)") {
                guard let f = p.coverPath, !Covers.isDrawn(f), let d = try? Data(contentsOf: Local.file(f)), d.count < Pack.PICTURE else { return Sync.cover(p) }
                return Sync.cover(p).with(obj(["Picture": Seal.text(d)]))
            }
            put("order/\(p.id)") { Sync.shared(p.tracks).map(\.key).json }
            for t in p.tracks { put("in/\(p.id)/\(t.key)") { t.json } }
        }
        put("lists") { app.playlists.map(\.id).json }
        for c in s.collections { put("saved/\(c.id)") { c.json } }
        for (k, l) in app.imported { put("tracks/\(k)") { l.json } }
        for a in s.hidden { put("away/\(a)") { .bool(true) } }
        put("pinned") { s.pinned.json }
        for a in news.artists { put("follow/\(a.id)") { a.json } }
        for e in Not.entries { put("not/\(e.called)") { e.json } }
        for (k, p) in deck.prefsJson.map { put("song/\(k)") { p } }
        for (k, v) in Yt.all.picked { put("pick/\(k)") { v.json } }
        put("cleared") { cleared.json }
        for (k, v) in s.taste.json.map { put("taste/\(k)") { v } }
        for (k, v) in Sync.look(s) { put(k) { v } }
        return out
    }

    // MARK: - changes here

    private static let FILES: Set<String> = ["liked.json", "playlists.json", "library-tracks.json", "settings.json", "releases.json", "not-interested.json", "songs.json", "picked.json"]
    @ObservationIgnored private var stirring: Task<Void, Never>?
    private func stirred(_ file: String) {
        guard isOn, Sync.FILES.contains(file), stirring == nil else { return }
        stirring = Task { try? await Task.sleep(for: .milliseconds(700)); stirring = nil; notice(); push() }
    }
    private func notice() { if app.ready, !ledger.epoch.isEmpty, ledger.notice(all(), Ledger.now) { save() } }

    private func push() { for (name, u) in ups where u.greeted { push(name) } }
    private func push(_ name: String) {
        guard let d = devices.first(where: { $0.called == name }) else { return }
        for g in 0...1 where d.on(g) {
            guard let u = ups[name] else { return }
            let news = ledger.since(u.sent[g], look: g == 1)
            guard let upto = news.last?.s else { continue }
            let rest = news.filter { !u.theirs.contains("\($0.c.t) \($0.c.k)") }
            let parts = rest.isEmpty ? [[]] : stride(from: 0, to: rest.count, by: 300).map { Array(rest[$0..<min($0 + 300, rest.count)]) }
            for (n, part) in parts.enumerated() {
                let v = values(Set(part.filter { !$0.gone && $0.c.v == nil }.map(\.c.k)))
                let list = part.compactMap { x -> Json? in
                    if x.gone { return Change(x.c.k, x.c.t, x.c.d, nil).json }
                    return (x.c.v ?? v[x.c.k]).map { Change(x.c.k, x.c.t, x.c.d, $0).json }
                }
                say(name, obj(["changes": obj(["group": g == 1 ? "look" : "library", "list": Json.array(list), "upto": n == parts.count - 1 ? upto : part.last!.s])]))
            }
            ups[name]?.sent[g] = upto
        }
    }
    @discardableResult private func say(_ to: String, _ j: Json) -> Bool { wire?.say(to, j) ?? false }

    // MARK: - changes from elsewhere

    private func apply(_ list: [Change], _ from: String, sure: Bool) {
        // (What was done here a moment ago has its time first.)
        notice()
        var fresh = list.filter { ledger.isNews($0) }
        if fresh.isEmpty { return }
        if !sure {
            let here = Set(all().map(\.0))
            func gone(_ k: String) -> [Change] { fresh.filter { $0.v == nil && $0.k.hasPrefix(k) && here.contains($0.k) } }
            let lists = gone("list/").map { String($0.k.dropFirst(5)) }.filter { l in app.playlists.contains { $0.id == l && $0.tracks.count >= 10 } }
            let songs = gone("in/").filter { c in !lists.contains { c.k.hasPrefix("in/\($0)/") } }.count
            if gone("like/").count + songs + gone("saved/").count + lists.count * 25 >= 50 {
                held = (from, (held?.all ?? []) + fresh.filter { $0.v == nil })
                fresh.removeAll { $0.v == nil }
                save()
                app.offer(tf("{0} removed a lot at once. Click to look at it", from)) { app.player = false; app.go(.setting("sync")) }
            }
        }
        // A playlist comes before its songs, and those before their order.
        func place(_ k: String) -> Int { switch k.before("/") { case "list": 0; case "in": 1; case "order": 2; case "lists": 3; default: 4 } }
        fresh = fresh.enumerated().sorted { (place($0.element.k), $0.offset) < (place($1.element.k), $1.offset) }.map(\.element)
        var lists = app.playlists, tracks = app.imported, plays = app.heard, s = app.set, taste = s.taste.json, looks = Json.object(.init([], [])), added: [Track] = [], artists = news.artists, prefs = deck.prefsJson
        var touched = Set<String>()
        let gone = Set(fresh.filter { $0.v == nil }.map(\.k))
        func order(_ j: Json) -> [String: Int] { Dictionary(j.strings.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { a, _ in a }) }
        func sorted<T>(_ all: [T], _ by: [String: Int], _ key: (T) -> String) -> [T] { all.enumerated().sorted { (by[key($0.element)] ?? .max, $0.offset) < (by[key($1.element)] ?? .max, $1.offset) }.map(\.element) }
        for c in fresh {
            let kind = c.k.before("/"), rest = c.k.contains("/") ? c.k.after("/") : ""
            touched.insert(["in", "order", "lists"].contains(kind) ? "list" : kind)
            switch kind {
            case "like": if let t = c.v.flatMap(Sync.song), t.key == rest { added.append(t) }
            case "list":
                guard let j = c.v else { lists.removeAll { $0.id == rest }; break }
                var p = Playlist(j)
                if p.id != rest { break }
                p.coverUrl = Pack.picture(p.coverUrl)
                p.coverPath = Pack.keep(picture: j["Picture"].str) ?? p.coverPath.flatMap { Covers.isDrawn($0) ? $0 : nil }
                if let i = lists.firstIndex(where: { $0.id == rest }) { p.tracks = lists[i].tracks; lists[i] = p } else { p.tracks = []; lists.append(p) }
            case "in":
                let l = rest.before("/"), k = rest.after("/")
                guard let i = lists.firstIndex(where: { $0.id == l }) else { break }
                if let j = c.v { if !lists[i].tracks.contains(where: { $0.key == k }), let t = Sync.song(j), t.key == k { lists[i].tracks.append(t) } } else { lists[i].tracks.removeAll { $0.key == k } }
            case "order": if let j = c.v, let i = lists.firstIndex(where: { $0.id == rest }) { lists[i].tracks = sorted(lists[i].tracks, order(j), \.key) }
            case "lists": if let j = c.v { lists = sorted(lists, order(j), \.id) }
            case "saved":
                s.collections.removeAll { $0.id == rest }
                if let j = c.v { var k = Kept(j); k.image = Pack.picture(k.image); if k.id == rest { s.collections.append(k) } }
            case "tracks": tracks[rest] = c.v.map(Pack.songs)
            case "away": s.hidden.removeAll { $0 == rest }; if c.v != nil { s.hidden.append(rest) }
            case "pinned": if let j = c.v { s.pinned = j.strings }
            case "follow":
                artists.removeAll { $0.id == rest }
                if let j = c.v { var a = Followed.read(j); a.image = Pack.picture(a.image); if a.id == rest { artists.append(a) } }
            case "not": Not.one(rest, c.v)
            case "song": let all = prefs.map.filter { $0.key != rest } + (c.v.map { [(key: rest, value: $0)] } ?? []); prefs = .object(.init(all.map(\.key), all.map(\.value)))
            case "pick": Yt.take(pick: rest, c.v?.str)
            case "cleared": if let at = c.v?.str { cleared = at; plays.removeAll { $0.at <= at } }
            case "taste": if let j = c.v { taste = taste.with(.object(.init([rest], [j]))) }
            case "look":
                guard let j = c.v else { break }
                let a = rest.before("/")
                looks = looks.with(.object(.init([a], [rest.contains("/") ? (looks[a].there ?? .object(.init([], []))).with(.object(.init([rest.after("/")], [j]))) : j])))
            default: break
            }
        }
        if touched.contains("follow") { news.put(artists) }
        if touched.contains("song") { deck.put(prefs: prefs) }
        if touched.contains("taste") { s.taste = Taste(taste) }
        if !looks.map.isEmpty { s = Pack.taken(s, looks) }
        app.change { $0 = s }
        // (The order both have: the one that was liked last is first.)
        var liked = app.liked
        if touched.contains("like") {
            let times = Dictionary(fresh.map { ($0.k, $0.t) }, uniquingKeysWith: max), new = Set(added.map(\.key))
            func time(_ t: Track) -> Int64 { t.localPath != nil ? Ledger.LONG_AGO : times["like/\(t.key)"] ?? ledger.time("like/\(t.key)") }
            liked = (added + liked.filter { !new.contains($0.key) && !gone.contains("like/\($0.key)") }).enumerated().map { ($0.offset, time($0.element), $0.element) }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }.map { $0.2 }
        }
        if !touched.isDisjoint(with: ["like", "list", "tracks", "cleared"]) { app.library = Yield.Shelves(liked: liked, playlists: lists, imported: tracks, heard: plays) }
        // What it looks like here now, so nobody takes it for something that was done here.
        let now = Dictionary(all(), uniquingKeysWith: { a, _ in a })
        for c in fresh { ledger.take(c, c.v == nil ? 0 : c.k == "look/OwnThemes" ? Sync.mark(c.v!.written) : now[c.k]) }
        notice()
        save()
        if !touched.isDisjoint(with: ["like", "list", "tracks", "saved"]) { app.fillShelves() }
        if !touched.isDisjoint(with: ["like", "not", "taste", "cleared"]) { app.learnHabits() }
    }
    /// Who a song is for the others, who don't have its file.
    private static func abroad(_ s: Track) -> String { Track(s.json.with(obj(["LocalPath": nil]))).key }
    private static func song(_ j: Json) -> Track? { Pack.songs(.array([j])).first }

    /// The songs that were removed elsewhere, very many at once: gone here as well, or kept on both.
    func settle(remove: Bool) {
        guard let (from, all) = held else { return }
        held = nil
        if remove { carry.keepFile("before-sync.json"); apply(all, from, sure: true) } else { let keys = Set(all.map(\.k)); ledger.touch(Ledger.now) { keys.contains($0) } }
        save(); push()
    }

    // MARK: - what was listened to

    /// A play has no name; this is how two devices find out which ones the other one has.
    private static func print(_ l: Listen) -> Int64 { Int64("\(l.at)|\(l.key)".utf8.reduce(UInt32(0x811C9DC5)) { ($0 ^ UInt32($1)) &* 0x01000193 }) }
    func played(_ l: Listen) { if isOn { tell(plays: [l], not: nil) } }
    private func tell(plays all: [Listen], not: String?) {
        for (name, u) in ups where u.greeted && name != not && devices.contains(where: { $0.library.on && $0.called == name }) { say(name, plays: all) }
    }
    private func say(_ to: String, plays all: [Listen]) { for i in stride(from: 0, to: all.count, by: 200) { say(to, obj(["plays": Array(all[i..<min(i + 200, all.count)])])) } }
    private func take(plays j: Json, _ from: String) {
        let have = Set(app.heard.map(Sync.print))
        let new = j.list.map { Listen($0) }.filter { $0.at.count >= 19 && $0.at > cleared && !have.contains(Sync.print($0)) }.map { l -> Listen in var n = l; n.image = Pack.picture(l.image); return n }
        if new.isEmpty { return }
        // (When they only just got to know each other, their totals have these in them.)
        stats.add(all: new, count: ups[from]?.new != true)
        let all = Array((app.heard + new).sorted { $0.at > $1.at }.prefix(2000))
        app.heard = all
        Store.save("listening.json") { all.json }
        app.learnHabits()
        tell(plays: new, not: from)
    }
    /// It was cleared here, so it's cleared everywhere. (Or not, if that wasn't meant.)
    @discardableResult func clear(_ at: String) -> String { let was = cleared; cleared = at; if isOn { notice(); save(); push() }; return was }

    // MARK: - beginning and ending

    /// Only for trying it out with a program on the same computer: my port, and the other one's.
    @ObservationIgnored var ports: (UInt16, UInt16)?
    private func around(_ port: UInt16, _ more: UInt16 = 0) -> @Sendable () -> Nearby.Around { let p = ports, me = id; return { (p.map { Nearby.Around.here($0.0 + more, $0.1 + more) } ?? Nearby.Around.real(port)).attached(me) } }

    func start() {
        let j = Store.load("devices.json")
        id = j["id"].str ?? ""
        devices = j["devices"].list.compactMap { Device($0) }
        left = j["left"].list.compactMap { Device($0) }
        cleared = j["cleared"].str ?? ""
        let h = j["held"]["list"].list.map { Change($0) }
        if !h.isEmpty { held = (j["held"]["from"].str ?? "", h) }
        Store.stirred.value = { f in DispatchQueue.main.async { MainActor.assumeIsolated { sync.stirred(f) } } }
        if isOn || !left.isEmpty { 
            ledger = Ledger(Store.load("ledger.json"), Ledger.now)
            let away = ledger.unused("away/").filter { !app.set.hidden.contains($0) }
            if !away.isEmpty { app.change { $0.hidden += away } }
            notice(); connect()
        }
    }
    private func save() {
        let known = obj(["id": id, "devices": Json.array(devices.map(\.json)), "left": Json.array(left.map(\.json)), "cleared": cleared, "held": held.map { obj(["from": $0.from, "list": Json.array($0.all.map(\.json))]) }]), all = ledger
        // (The ledger first: if it all ends in between, something comes once more. The other way round it would be missing.)
        Store.save("ledger.json") { all.json }
        Store.save("devices.json") { known }
    }
    private func connect() {
        let peers = (devices + left).map { Wire.Peer(pair: $0.pair, at: $0.at) }
        if peers.isEmpty { wire?.stop(); wire = nil } else if let wire { wire.set(peers) }
        else { wire = Wire(around(Nearby.SYNC), peers) { e in DispatchQueue.main.async { MainActor.assumeIsolated { sync.happened(e) } } } }
    }
    /// The network is another one.
    func lookAgain() { wire?.nudge() }
    /// The phone puts an app to sleep that's out of sight and plays nothing, and its connections end with that: they're made anew afterwards.
    func front(_ now: Bool) {
        // (Not when it's looking already: iOS asks whether Yield may into the network, and the app is in front again after that.)
        if page { if now { if talks.isEmpty, case .rest = step { look() } } else { rest() } }
        if devices.isEmpty && left.isEmpty { return }
        behind = !now
        if !now { return rests() }
        if wire?.isBroken == true { stop() }
        if wire == nil { connect() } else { wire?.nudge() }
        if let d = driving, !up.contains(d) { waitFor(d) }
    }
    /// The app is out of sight.
    @ObservationIgnored private var behind = false
    private func rests() { if behind, !deck.playing, !deck.busy { stop() } }
    private func stop() { wire?.stop(); wire = nil; for n in ups.keys { gone(n) } }
    private func gone(_ name: String) { ups[name] = nil; up.remove(name); if name == driving { waitFor(name) } else { there[name] = nil } }

    // MARK: - the whole app as a remote

    var driven: Device? { driving.flatMap { d in devices.first { $0.called == d } } }
    /// Whether what's tapped gets there right now.
    var reaches: Bool { driving.map { up.contains($0) } ?? false }

    /// From now on that device is controlled, or this phone plays for itself again.
    func drive(_ d: String?) {
        if d == driving { return }
        if d != nil { deck.pause() }
        driving = d
        if let n = driven?.name { app.done(tf("You're controlling {0}", n)) } else { app.tell(t("Back on this phone")) }
        stage.turned()
    }
    /// The button for it: a list of who can be controlled, this phone first. Without any device it says how to get one.
    func press() {
        if devices.contains(where: { $0.remote.on }) { app.sheet = .devices } else { app.offer(t("No device is connected. Sync one in Settings, Device Sync")) { app.go(.setting("sync"), name: t("Device Sync")) } }
    }
    /// It may only be gone for a moment: until then the app stays with it.
    private func waitFor(_ name: String) {
        Task {
            try? await Task.sleep(for: .seconds(8))
            if driving != name || up.contains(name) || behind { return }
            let n = driven?.name ?? ""
            driving = nil
            there[name] = nil
            stage.turned()
            app.tell(tf("{0} can't be reached", n))
        }
    }
    /// Nobody may control it any more, or it isn't attached.
    private func stopDriving(_ name: String) { there[name] = nil; if driving == name { driving = nil; stage.turned() } }

    /// A song the way another device can use it: without the file that's only here, and with its cover.
    func taken(_ s: Track) -> Json { s.json.with(obj(["LocalPath": nil, "ImageUrl": Links.cover(s).flatMap { $0.hasPrefix("http") ? $0 : nil }])) }
    func add(_ songs: [Track], to: String, next: Bool) {
        if songs.isEmpty { return }
        guess(to) { n in
            let new = songs.enumerated().map { Next(song: $1, queued: true, at: $0) }
            n.queue = Array((next ? new + n.queue : n.queue.filter(\.queued) + new + n.queue.filter { !$0.queued }).prefix(60))
        }
        order(to, "add", obj(["songs": Json.array(songs.prefix(3000).map(taken)), "next": next]))
        app.done(tf("Added to the queue on {0}", devices.first { $0.called == to }?.name ?? ""))
    }

    /// The page is closed: nobody is looked for any more.
    func rest() { talks.forEach { $0.stop() }; talks = []; number += 1; near = []; step = .rest }
    func close() { rest(); page = false; UIApplication.shared.isIdleTimerDisabled = false }

    /// The page is open: looks for others that have it open, and can be found by them.
    func look() {
        rest()
        page = true
        UIApplication.shared.isIdleTimerDisabled = true
        if id.isEmpty { id = Seal.text(Seal.random(12)); save() }
        let k = Seal.random(32), n = number, me = Carry.me, a = around(Nearby.ATTACH, 20)()
        guard a.isSomewhere else { step = .failed(t("This phone isn't in a Wi-Fi right now")); return }
        key = k
        let pack = obj(["attach": 1, "id": id, "name": me.name, "system": me.system, "key": Seal.text(k)]).data
        talks = [Nearby.send(a, me, obj(["attach": 1]), pack) { e in DispatchQueue.main.async { MainActor.assumeIsolated { sync.said(n, true, e) } } },
                 Nearby.receive(a, me) { e in DispatchQueue.main.async { MainActor.assumeIsolated { sync.said(n, false, e) } } }]
    }
    func pick(_ d: Nearby.Device) { talks.first?.pick(d); step = .picked(d.who) }
    func answer(_ yes: Bool) { talks.last?.answer(yes); if !yes { step = .rest } }

    private func said(_ n: Int, _ looks: Bool, _ e: Nearby.Event) {
        if n != number { return }
        let who: Nearby.Who
        switch step { case .picked(let w), .met(let w, _), .asked(let w, _): who = w; default: who = Nearby.Who() }
        switch e {
        case .found(let all): near = all
        case .met(let w, let number, _): step = looks ? .met(w, number) : .asked(w, number)
        case .sent: if let k = key { key = nil; if let d = Device(key: Seal.text(k), name: who.name, system: who.system) { attach(d, asked: true) } }
        case .got(let b): if let j = try? Json.parse(b), j["attach"].int == 1, let d = Device(key: j["key"].str ?? "", id: j["id"].str ?? "", name: who.name, system: who.system) { attach(d, asked: false) }
        case .failed(let why):
            var asked = looks
            if case .asked = step { asked = true }
            if !asked { return }
            rest()
            switch why {
            case .no: step = .failed(tf("{0} said no", who.name))
            case .gone: step = .failed(who.name.isEmpty ? t("The other device went away") : tf("{0} can't be reached", who.name))
            case .other: step = .failed(t("One of the two needs an update of Yield"))
            case .network: step = .failed(t("Yield can't open a connection in this network"))
            }
        default: break
        }
    }

    private func attach(_ d: Device, asked: Bool) {
        rest()
        // (As it was before, on the disk: whatever goes wrong, nothing is lost. It can be opened in Your data.)
        carry.keepFile("before-sync.json")
        left.removeAll { !d.id.isEmpty && $0.id == d.id }
        devices.removeAll { $0.key == d.key || !d.id.isEmpty && $0.id == d.id }
        var n = d
        (n.library, n.remote, n.look) = (Switch(true, 1), Switch(true, 1), Switch(false, 1))
        devices.append(n)
        if ledger.epoch.isEmpty { ledger = Ledger(me: id, epoch: Seal.text(Seal.random(9))); _ = ledger.notice(all(), Ledger.now, first: asked ? 2 : 1) }
        save(); connect()
        app.done(tf("Synced with {0}", d.name))
    }

    /// Not attached any more. What's in the library stays on both.
    func letGo(_ called: String, tell: Bool = true) {
        guard let i = devices.firstIndex(where: { $0.called == called }) else { return }
        let d = devices.remove(at: i), told = tell && say(called, obj(["bye": true]))
        stopDriving(called)
        if tell, !told { left = Array((left + [d]).suffix(8)) }
        if !tell { app.tell(tf("{0} doesn't sync any more", d.name)) }
        if devices.isEmpty { ledger = Ledger(); held = nil }
        save()
        Task { if told { try? await Task.sleep(for: .milliseconds(400)) }; connect() }
    }

    func turn(_ called: String, _ what: WritableKeyPath<Device, Switch>, _ on: Bool) {
        guard let i = devices.firstIndex(where: { $0.called == called }) else { return }
        devices[i][keyPath: what] = Switch(on, Ledger.now)
        if !devices[i].remote.on { stopDriving(called) }
        // (Whoever turns it on shows the others how it's done, as long as nothing was changed since they know each other.)
        if what == \Device.look, on { ledger.weigh(3) { $0.hasPrefix("look/") } }
        save()
        say(called, obj(["switch": devices[i].switches]))
        hello(called)
    }

    private func hello(_ called: String) {
        guard let d = devices.first(where: { $0.called == called }) else { return }
        let me = Carry.me
        say(called, obj(["hello": obj(["v": 1, "id": id, "name": me.name, "system": me.system, "epoch": ledger.epoch, "have": obj(["epoch": d.epoch, "library": d.got[0], "look": d.got[1]]), "switch": d.switches, "now": Ledger.now,
            "heard": d.library.on ? app.heard.map(Sync.print) : nil, "stats": d.library.on ? obj(["seconds": stats.seconds, "plays": stats.plays, "since": stats.since]) : nil])]))
    }

    private func happened(_ e: Wire.Event) {
        switch e {
        case .up(let name, let at):
            if left.contains(where: { $0.called == name }) { say(name, obj(["bye": true])); left.removeAll { $0.called == name }; return save() }
            guard let i = devices.firstIndex(where: { $0.called == name }) else { return }
            devices[i].at = at
            ups[name] = Up()
            notice(); hello(name)
        case .down(let name): gone(name); save()
        case .said(let name, let j): heard(name, j)
        }
    }

    private func heard(_ name: String, _ j: Json) {
        guard let i = devices.firstIndex(where: { $0.called == name }) else { return }
        if j["bye"].bool == true { return letGo(name, tell: false) }
        if let h = j["hello"].there {
            func text(_ k: String) -> String { String((h[k].str ?? "").prefix(60)) }
            devices[i].take(switches: h["switch"])
            (devices[i].id, devices[i].name, devices[i].system) = (text("id"), Nearby.plain(text("name")), text("system"))
            let new = devices[i].epoch.isEmpty
            if devices[i].epoch != text("epoch") { devices[i].epoch = text("epoch"); devices[i].got = [0, 0] }
            let d = devices[i]
            // (It was attached before, and then again.)
            devices.removeAll { $0.id == d.id && $0.key != d.key }
            var u = ups[name] ?? Up()
            let same = h["have"]["epoch"].str == ledger.epoch
            u.sent = same ? [h["have"]["library"].long ?? 0, h["have"]["look"].long ?? 0] : [0, 0]
            (u.greeted, u.said, u.at, u.new) = (true, 0, nil, u.new || new)
            ups[name] = u
            up.insert(name)
            if new, d.library.on { stats.atLeast(h["stats"]["seconds"].num ?? 0, h["stats"]["plays"].int ?? 0, h["stats"]["since"].str ?? "") }
            save(); push(name)
            if d.library.on, !h["heard"].isNull { let have = Set(h["heard"].list.compactMap(\.long)); say(name, plays: app.heard.filter { !have.contains(Sync.print($0)) }) }
            tellNow(again: true)
        } else if let s = j["switch"].there {
            let was = devices[i]
            devices[i].take(switches: s)
            if was.library.on != devices[i].library.on || was.remote.on != devices[i].remote.on || was.look.on != devices[i].look.on { if !devices[i].remote.on { stopDriving(name) }; save(); hello(name) }
        } else if let c = j["changes"].there {
            let g = c["group"].str == "look" ? 1 : 0, d = devices[i]
            if !d.on(g) { return }
            let list = c["list"].list.map { Change($0) }.filter { $0.k.hasPrefix("look/") == (g == 1) && !$0.k.isEmpty && $0.k.utf8.count < 2000 }
            ups[name]?.theirs.formUnion(list.map { "\($0.t) \($0.k)" })
            apply(list, d.name, sure: false)
            if let n = devices.firstIndex(where: { $0.called == name }) { devices[n].got[g] = c["upto"].long ?? devices[n].got[g] }
            save(); push()
        } else if !j["plays"].isNull { if devices[i].library.on { take(plays: j["plays"], name) } }
        else if let n = j["now"].there { if devices[i].remote.on { there[name] = Sync.read(n); if name == driving { jumps += 1; stage.turned() } } }
        // (Orders can have a place in them, too.)
        else if !j["at"].isNull, j["do"].isNull { there[name]?.at = j["at"].num ?? 0; there[name]?.playing = j["playing"].bool ?? false; there[name]?.since = Date(); if name == driving { jumps += 1 } }
        else if !j["do"].isNull, devices[i].remote.on { obey(j); tellNow(again: false) }
    }

    // MARK: - controlling others

    private static func read(_ j: Json) -> Now {
        func song(_ s: Json) -> Track { Track(s.with(obj(["LocalPath": nil, "ImageUrl": Pack.picture(s["ImageUrl"].str)]))) }
        return Now(song: j["song"].there.map(song), cover: Pack.picture(j["song"]["ImageUrl"].str), liked: j["liked"].bool ?? false, playing: j["playing"].bool ?? false, length: j["length"].num ?? 0, volume: j["volume"].num ?? 0, shuffle: j["shuffle"].int ?? 0,
            repeats: j["repeat"].int ?? 0, queue: j["queue"].list.map { Next(song: song($0["song"]), queued: $0["queued"].bool ?? false, at: $0["at"].int ?? 0) }, lists: j["lists"].list.map { ($0["id"].str ?? "", $0["name"].str ?? "") },
            at: j["at"].num ?? 0, speed: j["speed"].num ?? 1, since: Date())
    }
    func order(_ to: String, _ what: String, _ more: Json = .object(.init([], []))) {
        if !say(to, obj(["do": what]).with(more)) { app.tell(tf("{0} can't be reached", devices.first { $0.called == to }?.name ?? "")) }
    }
    /// Shows at once what was just asked for, until the other one says how it is.
    func guess(_ of: String, _ f: (inout Now) -> Void) { if var n = there[of] { n.at = n.position(Date()); n.since = Date(); f(&n); there[of] = n } }

    static func icon(_ system: String) -> String { ["android", "ios"].contains(system) ? "iphone" : "desktopcomputer" }
    /// "Add to queue" for these songs: where the app is, or on a device that's there.
    func queueEntry(_ songs: [Track]) -> Entry {
        let icon = "text.line.last.and.arrowtriangle.forward", all = players
        if all.isEmpty || driving != nil { return .act(icon, t("Add to queue")) { stage.queue(songs, next: false) } }
        return .more(icon, t("Add to queue")) { [self] in
            [.act("iphone", t("This phone")) { deck.queue(songs, next: false) }] + all.map { d in .act(Sync.icon(d.system), d.name, about: there[d.called]?.song?.title ?? "") { [self] in add(songs, to: d.called, next: false) } }
        }
    }

    // MARK: - being controlled

    private func now() -> Json {
        return obj(["song": deck.current.map(taken), "liked": deck.current.map { app.isLiked($0) } ?? false, "playing": deck.playing || deck.busy, "length": deck.length, "volume": Double(AVAudioSession.sharedInstance().outputVolume),
            "shuffle": !deck.shuffle ? 0 : deck.smart ? 2 : 1, "repeat": deck.repeats.rawValue, "queue": Json.array(deck.coming(60).map { obj(["song": taken($0.song), "queued": $0.queued, "at": $0.at]) }),
            "lists": Json.array(app.playlists.map { obj(["id": $0.id, "name": $0.name]) })])
    }
    @ObservationIgnored private var telling: Task<Void, Never>?
    /// Something about what's on here is different.
    func shown() {
        if isOn, !ups.isEmpty, telling == nil { telling = Task { try? await Task.sleep(for: .milliseconds(120)); telling = nil; tellNow(again: false) } }
        // (The music stopped, and nobody looks: the phone puts the app to sleep in a moment. The others should know it's gone, and not wait for it.)
        if behind, wire != nil, !deck.playing { Task { try? await Task.sleep(for: .seconds(3)); rests() } }
    }
    private func tellNow(again: Bool) {
        let who = devices.filter { $0.remote.on && ups[$0.called]?.greeted == true }
        if who.isEmpty { return }
        let v = now(), at = deck.position, plays = deck.playing, h = v.written.hashValue, speed = deck.soundNow.speed, date = Date()
        for d in who {
            guard let u = ups[d.called] else { continue }
            let moved = u.at.map { a, since, on in on != plays || abs(a + (on ? date.timeIntervalSince(since) * speed : 0) - at) > 1.2 } ?? true
            if u.said != h || again { ups[d.called]?.said = h; ups[d.called]?.at = (at, date, plays); say(d.called, obj(["now": v.with(obj(["at": at, "speed": speed]))])) }
            else if moved { ups[d.called]?.at = (at, date, plays); say(d.called, obj(["at": at, "playing": plays])) }
        }
    }
    private func obey(_ j: Json) {
        func n(_ k: String) -> Int { j[k].int ?? 0 }
        func coming() -> Play.Coming? { deck.coming().first { $0.queued == (j["queued"].bool ?? false) && $0.at == n("at") } }
        switch j["do"].str ?? "" {
        case "toggle": deck.toggle()
        case "play": if !deck.playing { deck.toggle() }
        case "pause": if deck.playing { deck.toggle() }
        case "next": deck.skip(byHand: true)
        case "previous": deck.previous()
        case "seek": deck.seek(j["at"].num ?? 0)
        case "volume": Loud.set(Float((j["to"].num ?? 0.5).clamped(0, 1)))
        case "shuffle": deck.toggleShuffle()
        case "repeat": deck.cycleRepeat()
        case "like": if let s = deck.current, j["key"].str == nil || j["key"].str == s.key || j["key"].str == Sync.abroad(s) { app.toggleLike(s) }
        case "keep": if let s = deck.current, let l = j["list"].str { app.add(to: l, [s]) }
        case "go": if let c = coming() { deck.play(c) }
        case "take": if let c = coming() { deck.takeOut(c) }
        case "move": deck.move(n("from"), n("to"))
        case "add": deck.queue(Pack.songs(j["songs"]), next: j["next"].bool ?? false)
        case "clear": deck.clear()
        case "start":
            let all = Pack.songs(j["songs"])
            if all.isEmpty { break }
            if let s = j["shuffled"].bool { deck.all(all, shuffled: s) } else { deck.list(all, j["at"].int.map { $0.clamped(0, all.count - 1) }, picked: j["picked"].bool ?? false) }
        default: break
        }
    }

    #if DEBUG
    /// For pictures: a PC that plays something, one that's near, one that asks.
    func pretend(_ what: String) {
        func d(_ n: UInt8, _ name: String, _ system: String) -> Device { var d = Device(key: Seal.text(Data(repeating: n, count: 32)), id: name, name: name, system: system)!; (d.library, d.remote, d.look) = (Switch(true, 1), Switch(true, 1), Switch(n == 1, 1)); return d }
        devices = [d(1, "Gaming PC", "windows"), d(2, "Pixel 9", "android")]
        let pc = devices[0].called, l = app.liked
        up = [pc]
        there[pc] = Now(song: l[safe: 2], cover: l[safe: 2].flatMap(Links.cover), liked: true, playing: true, length: 200, volume: 0.6, shuffle: 1, queue: l.dropFirst(3).prefix(12).enumerated().map { Next(song: $1, queued: $0 < 2, at: $0) }, at: 84)
        if what == "drive" { driving = pc; stage.turned() } else { driving = nil }
        if what == "asked" { devices = []; step = .asked(Nearby.Who(name: "Gaming PC", system: "windows"), "482 913") }
    }
    var told: String { "\({ if case .asked = step { return "asks, " }; return "" }())devices \(devices.map { "\($0.name) \($0.library.on) \($0.remote.on) \($0.look.on)" }), up \(up.count), near \(near.count), liked \(app.liked.count), lists \(app.playlists.count), plays \(app.heard.count), look \(app.set.look), there \(there.values.first?.song?.title ?? "-"), driving \(driving != nil), shows \(stage.current?.title ?? "-") \(stage.playing ? "plays" : "rests") at \(Int(stage.position)), \(stage.coming(99).count) next" }
    func pickFirst() { if let d = near.first { pick(d) } }
    #endif
}
