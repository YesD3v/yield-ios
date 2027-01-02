// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Network
import Observation
import SwiftUI

enum MainTab: String, CaseIterable, Hashable { case home, explore, library, search }

/// What a page shows.
enum Place: Hashable {
    case liked, downloads, local, releases
    case mine(String), kept(String), album(String), playlist(String)
    /// All of an artist's songs: the playlist's id, and the artist.
    case songs(String, artist: String)
    case artist(String)
    case browse(String, params: String?, title: String)
    case mix(String)
    /// Something behind a link.
    case at(String)
    /// An album known by its name.
    case named(String, artist: String)
    case namedArtist(String)
    /// "playlists", "artists", "albums", "songs", "downloads" or "local"; `here`: only what's downloaded.
    case shelf(String, here: Bool)
    case setting(String)
}

/// A page that's open, and everything it remembers while it is.
@MainActor @Observable final class Open: Hashable, Identifiable {
    let place: Place
    nonisolated let number: Int
    var page: Page? { didSet { arrange() } }
    var loading = false
    var error: String?
    var filter = "" { didSet { find() } }
    /// 0 as it is, 1 title, 2 artist, 3 album, 4 length, 5 newest first; and whether it's turned round.
    var sort = 0 { didSet { arrange() } }
    var down = false { didSet { arrange() } }
    var progress: (Int, Int)?
    /// The picture and the name of what was tapped to get here: they're there before the page is.
    var image: String?
    var name = ""
    /// Which cover it came out of, so it can fly from there to its place, and back.
    @ObservationIgnored var from: String?
    @ObservationIgnored let asked = Asked()
    /// A dark picture is at the very top of the screen: the clock and the buttons have to be white on it.
    var dark = false

    /// All of the page's songs in the order picked: what plays, and what's queued and downloaded.
    private(set) var songs: [Track] = []
    /// What the search field finds, in the order picked.
    private(set) var shown: [Track] = []

    init(_ p: Place) { place = p; number = app.number() }
    nonisolated static func == (a: Open, b: Open) -> Bool { a === b }
    nonisolated func hash(into h: inout Hasher) { h.combine(number) }

    private func arrange() {
        let all = page?.songs ?? []
        func by(_ f: (Track) -> String) -> [Track] { all.map { (f($0), $0) }.sorted { $0.0 < $1.0 }.map(\.1) }
        let sorted: [Track]
        switch sort {
        case 1: sorted = by { $0.title.lowercased() }
        case 2: sorted = by { "\($0.primaryArtist.lowercased())\u{1}\($0.album.lowercased())" }
        case 3: sorted = by { $0.album.lowercased() }
        case 4: sorted = all.sorted { $0.duration < $1.duration }
        case 5: sorted = all.reversed() // songs go in at the end
        default: sorted = all
        }
        songs = down ? sorted.reversed() : sorted
        find()
    }
    private func find() { let q = filter.trimmed; shown = q.isEmpty ? songs : songs.filter { $0.title.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q) || $0.album.localizedCaseInsensitiveContains(q) } }
}
/// What was asked for already.
final class Asked { var all = Set<String>() }

/// An entry of a menu.
enum Entry {
    case act(String, String, about: String = "", red: Bool = false, on: Bool = false, () -> Void)
    /// Asks first, in place: what it says then, and what the second tap does.
    case sure(String, String, asks: String, () -> Void)
    /// Opens more choices.
    case more(String, String, about: String = "", () -> [Entry])
    /// Two big buttons next to each other, at the top.
    indirect case pair(Entry, Entry)
    case line
}

enum Sign { case info, busy, done, error }
/// What the pill at the top says.
struct Notice: Identifiable { let id: Int; let text: String; let sign: Sign; var part: Double?; var click: (@MainActor () -> Void)? }

/// Something in the library.
struct LibItem: Identifiable, Hashable {
    let key: String, title: String, subtitle: String, image: String?, place: Place?
    /// 0 playlists, 1 albums, 2 on this phone, 3 artists, 4 songs.
    let group: Int
    var added = "", from: Service?, song: Track?, icon: String?
    /// Made with AI, says who.
    var ai: Ai.Says?
    var id: String { key }
}

/// An imported song it isn't sure about.
@MainActor @Observable final class Doubt: Identifiable {
    let song: Track, why: String, choices: [Candidate]
    var pick: String?
    var settled = false
    init(_ s: Track, _ why: String, _ c: [Candidate], _ pick: String?) { song = s; self.why = why; choices = c; self.pick = pick }
}

/// Other uploads for a song that plays the wrong one.
@MainActor @Observable final class Wrong: Identifiable {
    let song: Track
    var choices: [Candidate] = []
    var busy = true
    var pick: String?
    init(_ s: Track) { song = s; pick = Yt.known(s) }
}

/// The sheet a playlist is made or changed in.
@MainActor @Observable final class Editor: Identifiable {
    let of: String?, songs: [Track]
    var name: String
    var about: String
    /// Pictures to pick from: its own, the first song's, and Yield's.
    var pictures: [String] = []
    private let first: String?
    var hue: Float
    var at: Int
    init(_ id: String?, _ name: String, _ about: String, _ songs: [Track], cover: String?, song: String?) {
        let own = cover.flatMap { $0.hasPrefix("wave:") ? nil : $0 }, pictures = [own, song == cover ? nil : song].compactMap { $0 }, parts = cover.flatMap(Presets.parts)
        of = id; self.name = name; self.about = about; self.songs = songs; first = song
        hue = parts?.hue ?? Presets.HUES[Int.random(in: 0..<(Presets.HUES.count - 1))]
        at = parts.map { pictures.count + $0.style } ?? (id == nil ? pictures.count + Int.random(in: 0..<Presets.STYLES) : 0)
        self.pictures = pictures
    }
    var count: Int { pictures.count + Presets.STYLES }
    func url(_ i: Int) -> String { pictures[safe: i] ?? "wave:\(i - pictures.count):\(Presets.num(hue))" }
    /// What to remember: nil is the first song's picture, whichever song that is.
    var chosen: String? { first != nil && pictures[safe: at] == first ? nil : url(at) }
}

/// What can slide up from the bottom.
enum Sheet: Identifiable {
    case words, sound, update, review, sections, buttons, devices, credits(Track), editor(Editor), wrong(Wrong), theme(ColorTheme?)
    var id: String {
        switch self { case .words: "words"; case .sound: "sound"; case .update: "update"; case .review: "review"; case .sections: "sections"; case .buttons: "buttons"; case .devices: "devices"; case .credits(let s): "credits \(s.key)"; case .editor: "editor"; case .wrong(let w): "wrong \(w.song.key)"; case .theme: "theme" }
    }
}

/// Everything Yield knows and does. It lives on the main thread; slow work runs elsewhere and comes back with what it found.
@MainActor let app = Yield()

@MainActor @Observable final class Yield {
    @ObservationIgnored private var numbers = 0
    func number() -> Int { numbers += 1; return numbers }
    @ObservationIgnored let started = Date()

    /// Does something slow elsewhere, and goes on here with what came of it (unless it was called off).
    @discardableResult func work<T>(_ f: @escaping () async throws -> T, _ then: @escaping @MainActor (Result<T, Error>) -> Void = { _ in }) -> Task<Void, Never> {
        Task.detached(priority: .userInitiated) {
            let r: Result<T, Error>
            do { r = .success(try await f()) } catch { r = .failure(error) }
            if Task.isCancelled { return }
            await MainActor.run { then(r) }
        }
    }
    @discardableResult func later(_ seconds: Double, _ act: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        Task { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { act() } }
    }

    // MARK: - what's kept

    private(set) var set = Settings()
    private(set) var liked: [Track] = [] { didSet { likedKeys = Set(liked.map(\.key)); shelves += 1 } }
    private var likedKeys = Set<String>()
    private(set) var playlists: [Playlist] = [] { didSet { shelves += 1 } }
    /// The songs of kept playlists and albums, by their id.
    private(set) var imported: [String: [Track]] = [:] { didSet { shelves += 1 } }
    var heard: [Listen] = []
    var home = Home()
    var homeBusy = false
    private(set) var locals: [Track] = [] { didSet { shelves += 1 } }
    private var faces: [String: String] = [:]
    @ObservationIgnored private var facesAsked = Set<String>()
    private(set) var ready = false

    /// Goes up with everything the library's lists are made of.
    private var shelves = 0
    @ObservationIgnored private var made: [String: (Int, Any)] = [:]
    /// Works something out about the library once, until the library changes.
    private func once<T>(_ name: String, _ make: () -> T) -> T {
        let now = shelves &* 65_537 &+ loads.version
        if let (at, v) = made[name], at == now, let v = v as? T { return v }
        let v = make()
        made[name] = (now, v)
        return v
    }

    func change(_ f: (inout Settings) -> Void) {
        let old = set
        var new = set
        f(&new)
        if new == old { return }
        set = new
        Store.save("settings.json") { new.json }
        if new.language != old.language { Lang.shared.set(new.language) }
        if new.taste.aiHide != old.taste.aiHide || new.taste.aiTag != old.taste.aiTag || new.taste.aiList != old.taste.aiList { aiChanged() }
        if new.sound != old.sound || new.sameLoudness != old.sameLoudness || new.loudnessLevel != old.loudnessLevel || new.pauseOnUnplug != old.pauseOnUnplug { deck.sound() }
        if new.audioQuality != old.audioQuality { Yt.quality = Quality(rawValue: new.audioQuality) ?? .high }
        if new.cacheLimitMb != old.cacheLimitMb { Cache.limit = Int64(new.cacheLimitMb) << 20 }
        if new.proxyMode != old.proxyMode || new.proxy != old.proxy || new.proxyOnlyYoutube != old.proxyOnlyYoutube { Net.use(new.proxyMode, new.proxy, onlyYoutube: new.proxyOnlyYoutube) }
        Local.wanted = new.lossless
        if new.collections != old.collections || new.libraryOrder != old.libraryOrder || new.offlineMode != old.offlineMode || new.pinned != old.pinned || new.hidden != old.hidden || new.language != old.language { shelves += 1 }
    }

    /// Reads what's needed for the first screen; the rest comes right after.
    func open() {
        let m = FileManager.default
        let data = m.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Yield"), local = m.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Yield")
        Store.open(data: data, local: local)
        Local.folder = m.urls(for: .documentDirectory, in: .userDomainMask)[0]
        Lang.shared.file = { n in Bundle.main.url(forResource: n, withExtension: nil, subdirectory: "Languages").flatMap { try? Data(contentsOf: $0) } }
        Covers.pictures = Bundle.main.url(forResource: "pictures", withExtension: "ttf").flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
        Yt.open(local)
        set = Settings(Store.load("settings.json"))
        Lang.shared.set(set.language)
        Net.offline = set.offlineMode
        Net.use(set.proxyMode, set.proxy, onlyYoutube: set.proxyOnlyYoutube)
        Local.wanted = set.lossless
        Ai.file = { Bundle.main.url(forResource: "ai-artists", withExtension: "json").flatMap { try? Data(contentsOf: $0) } }
        Ai.found = { DispatchQueue.main.async { MainActor.assumeIsolated { app.aiFound() } } }
        Ai.wants(set.taste)
        Yt.quality = Quality(rawValue: set.audioQuality) ?? .high
        watchNetwork()
        Yt.wake()
        Task {
            let limit = Int64(set.cacheLimitMb) << 20
            let (session, l) = await Task.detached { () -> (Json, [Track]) in Offline.open(); Not.open(); Ai.open(); Cache.limit = limit; return (Store.load("session.json"), Track.list(Store.load("liked.json"))) }.value
            liked = l
            deck.restore(session)
            let (h, p, i) = await Task.detached { (Home(Store.load("home-yield.json")), Store.load("playlists.json").list.map { Playlist($0) }, Dictionary(Store.load("library-tracks.json").map.map { ($0.key, Track.list($0.value)) }, uniquingKeysWith: { $1 })) }.value
            home = h
            playlists = p
            imported = i
            let (listens, photos) = await Task.detached { (Store.load("listening.json").list.map { Listen($0) }, Dictionary(Store.load("artist-photos.json").map.compactMap { k, v in v.str.map { (k, $0) } }, uniquingKeysWith: { $1 })) }.value
            heard = listens
            faces = photos
            news.open()
            ready = true
            learnHabits()
            sync.start()
            loads.wake()
            updates.open()
            // New picks once a day, with every start, or only when they're asked for.
            if set.taste.newPicks == "start" { buildHome(UInt64.random(in: 0 ... .max)) } else if home.shelves.isEmpty || !home.isToday && set.taste.newPicks == "daily" { buildHome() }
            findLocals()
            Task.detached(priority: .background) { Pictures.trim() }
            while true {
                try? await Task.sleep(for: .seconds(60))
                if home.day != Store.today, set.taste.newPicks == "daily" { buildHome() }
                news.watch()
                updates.watch()
            }
        }
    }

    // MARK: - the internet

    @ObservationIgnored private let paths = NWPathMonitor()
    private func watchNetwork() {
        paths.pathUpdateHandler = { p in
            let on = p.status != .unsatisfied, metered = p.isExpensive || p.isConstrained
            DispatchQueue.main.async { MainActor.assumeIsolated { app.isMetered = metered; app.network(on) } }
        }
        paths.start(queue: DispatchQueue(label: "network"))
        // Something didn't answer: maybe it's the connection.
        Net.doubt = { DispatchQueue.main.async { MainActor.assumeIsolated { if app.paths.currentPath.status == .unsatisfied { app.network(false) } } } }
    }
    @ObservationIgnored private(set) var isMetered = false
    private(set) var lost = false { didSet { shelves += 1 } }
    /// Nothing can be fetched now: there's no internet, or offline mode is on.
    var cutOff: Bool { lost || set.offlineMode }

    private func network(_ on: Bool) {
        Net.lost = !on
        sync.lookAgain()
        if lost == !on { return }
        Store.log("network: \(on ? "on" : "off")")
        lost = !on
        if on { missed(); Yt.wake() }
    }
    /// What couldn't be had without the internet is fetched now.
    private func missed() {
        if cutOff || !ready { return } // (what's kept isn't read yet: it's all asked for right after that)
        for s in stacks.values { if let o = s.last, o.error != nil { load(o) } }
        if tab == .explore { loadExplore() }
        if searchLimited != nil { search(query, now: true) }
        if home.shelves.isEmpty { buildHome() }
        deck.missed()
    }
    func setOffline(_ on: Bool) {
        change { $0.offlineMode = on }
        Net.offline = on
        if on { loads.pause() } else { missed() }
        tell(t(on ? "Offline mode: only what's on this phone plays" : "Offline mode is off"))
    }

    // MARK: - what the pill at the top says

    private(set) var notice: Notice?
    @ObservationIgnored private var noticeEnds: Task<Void, Never>?

    /// How long something is said: at least this many seconds, and long enough to read it.
    @discardableResult private func say(_ text: String, _ sign: Sign, _ seconds: Double?, _ click: (@MainActor () -> Void)?) -> Int {
        let n = number()
        noticeEnds?.cancel()
        notice = Notice(id: n, text: text, sign: sign, click: click)
        if let seconds { noticeEnds = later(max(seconds, 1.2 + Double(text.count) * 0.045)) { [self] in if notice?.id == n { notice = nil; loads.show() } } }
        return n
    }
    func tell(_ text: String) { say(text, .info, 2.6, nil) }
    func working(_ text: String) -> Int { say(text, .busy, nil, nil) }
    func done(_ text: String) { say(text, .done, 2.4, nil) }
    /// Says something a tap can do something about.
    func offer(_ text: String, _ click: @escaping @MainActor () -> Void) { say(text, .info, 6, click) }
    func fail(_ text: String, _ e: Error? = nil) {
        if let e { Store.log("\(text): \(said(e))") }
        let why = (e as? Trouble)?.plain.map { t($0) }
        say(why.map { "\(text): \($0)" } ?? text, .error, 5, nil)
    }
    func progress(_ number: Int, _ text: String?, _ part: Double?) { if let n = notice, n.id == number { notice = Notice(id: n.id, text: text ?? n.text, sign: n.sign, part: part, click: n.click) } }
    func drop(_ number: Int) { if notice?.id == number { notice = nil; loads.show() } }
    /// The downloads' own notice gives way to anything else that's said.
    func standing(_ number: Int, _ text: String, _ part: Double?, _ click: @escaping @MainActor () -> Void) { if notice == nil || notice?.id == number { notice = Notice(id: number, text: text, sign: .busy, part: part, click: click) } }
    func hush() { notice = nil }

    // MARK: - likes, playlists

    func isLiked(_ t: Track) -> Bool { likedKeys.contains(t.key) }
    func toggleLike(_ t: Track) {
        if isLiked(t) { liked.removeAll { $0.key == t.key } } else { liked.insert(own(t), at: 0) }
        let all = liked
        Store.save("liked.json") { all.json }
        refresh(.liked)
        deck.shown()
    }
    /// With its cover, if that was looked up.
    private func own(_ t: Track) -> Track { t.image == nil ? Links.cover(t).map { t.with(image: $0) } ?? t : t }
    private func savePlaylists() { let all = playlists; Store.save("playlists.json") { all.json } }
    private func saveImported() {
        if !ready { return Store.log("library: not saved before it was read") } // (what's in memory isn't all of it yet)
        let all = imported; Store.save("library-tracks.json") { all.json }
    }
    /// Pages that show this are filled again.
    private func refresh(_ p: Place) { for s in stacks.values { for o in s where o.place == p { load(o) } } }
    private func who(_ t: Track) -> String { "\(squash(cleanTitle(t.title)))|\(squash(t.primaryArtist))" }

    func add(to id: String, _ songs: [Track]) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        // The same song from another place counts too.
        var have = Set(playlists[i].tracks.map(who))
        let new = songs.map(own).filter { have.insert(who($0)).inserted }
        playlists[i].tracks += new
        savePlaylists()
        done(tf(new.isEmpty ? "Already in “{0}”" : "Added to “{0}”", playlists[i].name))
        refresh(.mine(id))
    }
    private func put(_ id: String, _ f: (inout Playlist) -> Void) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        f(&playlists[i])
        savePlaylists()
        refresh(.mine(id))
    }
    func remove(from id: String, _ song: Track) {
        guard let p = playlists.first(where: { $0.id == id }), let at = p.tracks.firstIndex(where: { $0 === song }) ?? p.tracks.firstIndex(where: { $0.key == song.key }) else { return }
        let gone = p.tracks[at]
        put(id) { $0.tracks.remove(at: at) }
        offer(tf("Removed “{0}”. Undo?", gone.title)) { [self] in put(id) { $0.tracks.insert(gone, at: min(at, $0.tracks.count)) } }
    }
    func reorder(_ id: String, _ tracks: [Track]) { put(id) { $0.tracks = tracks } }
    func deletePlaylist(_ id: String) {
        guard let at = playlists.firstIndex(where: { $0.id == id }) else { return }
        let gone = playlists.remove(at: at)
        savePlaylists()
        for k in MainTab.allCases { stacks[k]?.removeAll { $0.place == .mine(id) } }
        offer(tf("Deleted “{0}”. Undo?", gone.name)) { [self] in playlists.insert(gone, at: min(at, playlists.count)); savePlaylists() }
    }

    func edit(_ id: String?, _ songs: [Track] = [], name: String? = nil) {
        if let p = playlists.first(where: { $0.id == id }) {
            let picture = p.tracks.lazy.compactMap(\.image).first
            sheet = .editor(Editor(p.id, p.name, p.about, songs, cover: p.coverPath ?? p.coverUrl ?? (picture == nil ? Presets.forId(p.id, "").without(suffix: "|") : nil), song: picture))
        } else { sheet = .editor(Editor(nil, name ?? tf("My playlist {0}", playlists.count + 1), "", songs, cover: nil, song: songs.lazy.compactMap(Links.cover).first)) }
    }
    func keep(_ e: Editor) {
        sheet = nil
        let name = e.name.trimmed.some ?? t("New Playlist"), about = e.about.trimmed, cover = e.chosen
        if let id = e.of { return put(id) { $0.name = name; $0.about = about; $0.coverPath = cover; $0.coverUrl = nil } }
        let p = Playlist(id: String(format: "%016llx", UInt64.random(in: 0 ... .max)), name: name, about: about, coverPath: cover, tracks: e.songs.map(own), created: Store.now())
        playlists.insert(p, at: 0)
        savePlaylists()
        if e.songs.isEmpty { go(.mine(p.id), tab: .library) } else { done(tf("Added to “{0}”", p.name)) }
    }

    func isKept(_ id: String?) -> Bool { id != nil && set.collections.contains { $0.id == id } }
    func toggleKept(_ o: Open) {
        guard let page = o.page, let c = page.kept else { return }
        if isKept(c.id) { unkeep(c.id) } else { keep(c, page.songs); done(tf("Added “{0}” to your library", c.name)) }
    }
    private func keep(_ c: Kept, _ songs: [Track]) {
        var n = c
        n.added = Store.now()
        change { $0.collections.insert(n, at: 0) }
        imported[c.id] = songs
        saveImported()
    }
    /// Takes a saved album or playlist out of the Library. If songs of yours are from that album it would still be there because of them, so that one goes, too.
    /// (The songs stay liked, and in their playlists.)
    func unkeep(_ id: String) {
        guard let at = set.collections.firstIndex(where: { $0.id == id }) else { return }
        let c = set.collections[at], songs = imported[id]
        change { $0.collections.remove(at: at) }
        imported[id] = nil
        let by = Set(((songs ?? []).map(\.artist) + [c.owner]).flatMap { $0.split { $0 == "," || $0 == "&" } }.map { FromSongs.albumKey(String($0)) }.filter { !$0.isEmpty }), key = FromSongs.albumKey(c.name), hidden = set.hidden
        let gone = !c.kind.isAlbum ? [] : FromSongs.of(everySong).filter { $0.key == key && (by.isEmpty || !$0.names.isDisjoint(with: by)) && !$0.isAway(hidden) }.map(\.away)
        if !gone.isEmpty { change { $0.hidden += gone } }
        saveImported()
        offer(tf("Removed “{0}” from your library. Undo?", c.name)) { [self] in
            if isKept(c.id) { return }
            change { $0.collections.insert(c, at: min(at, $0.collections.count)); $0.hidden.removeAll(where: gone.contains) }
            imported[c.id] = songs
            saveImported()
        }
    }
    /// Takes an album out of the Library that's only there because of songs of yours. It's back when it's added by hand.
    private func hideAlbum(_ name: String) {
        guard let a = FromSongs.of(everySong).first(where: { $0.name == name }) else { return }
        change { $0.hidden.append(a.away) }
        offer(tf("Removed “{0}” from your library. Undo?", a.title)) { [self] in change { $0.hidden.removeAll { $0 == a.away } } }
    }
    func canLeave(_ i: LibItem) -> Bool { if case .kept? = i.place { return true }; return i.key.hasPrefix("album:") }
    func leaveLibrary(_ i: LibItem) { if case .kept(let id)? = i.place { unkeep(id) } else { hideAlbum(i.key) } }

    /// The songs and lists that are somebody's own, and what they heard: all of it at once.
    struct Shelves { var liked: [Track], playlists: [Playlist], imported: [String: [Track]], heard: [Listen] }
    var library: Shelves {
        get { Shelves(liked: liked, playlists: playlists, imported: imported, heard: heard) }
        set {
            (liked, playlists, imported, heard) = (newValue.liked, newValue.playlists, newValue.imported, newValue.heard)
            Store.save("liked.json") { newValue.liked.json }
            savePlaylists()
            saveImported()
            Store.save("listening.json") { newValue.heard.json }
        }
    }
    /// Pages with something from the library are filled again.
    func fillShelves() { for s in stacks.values { for o in s { switch o.place { case .liked, .mine, .kept: load(o); default: break } } } }
    /// Something was listened to, or allowed again. What's now left out goes from what Yield put in the queue, too.
    func learnHabits() {
        let (h, l, r) = (heard, liked, set.taste)
        work({ r.useSkips ? Habits.learn(h, l, r.again) : Habits() }) { [self] g in
            guard let new = try? g.get() else { return }
            let more = new.more(than: Habits.now)
            Habits.now = new
            skips += 1
            if more { deck.dropTurnedDown(Not.rules) }
        }
    }
    /// Goes up when it's worked out anew what's skipped too often.
    private(set) var skips = 0
    func anotherChance(_ key: String) { change { $0.taste.again[key] = Store.now() }; learnHabits() }
    /// What was worked out from the library is worked out again.
    func libraryIsNew() {
        for s in stacks.values { for o in s { switch o.place { case .liked, .mine, .kept: load(o); default: break } } }
        turned += 1
        dropTurnedDown()
        deck.shown()
        buildHome(UInt64.random(in: 0 ... .max))
    }

    /// A library from another Yield goes in beside what's here.
    func bring(_ s: Library) {
        var have = Set(liked.map(who))
        liked += s.liked.filter { have.insert(who($0)).inserted }
        let l = liked
        Store.save("liked.json") { l.json }
        playlists += s.playlists.filter { p in !playlists.contains { $0.id == p.id } }
        savePlaylists()
        let new = s.kept.filter { !isKept($0.id) }
        change { $0.collections += new }
        for c in new { if let songs = s.imported[c.id], !songs.isEmpty { imported[c.id] = songs } }
        saveImported()
        heard = Array((heard + s.heard).unique { $0.key + $0.at }.sorted { $0.at > $1.at }.prefix(2000))
        let h = heard
        Store.save("listening.json") { h.json }
        news.bring(s.artists)
        refresh(.liked)
        // The songs of lists that came by name only are fetched one after the other.
        let empty = new.filter { imported[$0.id] == nil }
        if !empty.isEmpty {
            work({ () -> [(String, [Track])] in
                var out: [(String, [Track])] = []
                for c in empty { if Net.gone { break }; if let p = try? await Links.open(Links.of(c)), !p.songs.isEmpty { out.append((c.id, p.songs)) } }
                return out
            }) { [self] r in for (id, songs) in (try? r.get()) ?? [] { imported[id] = songs }; saveImported() }
        }
        buildHome(UInt64.random(in: 0 ... .max))
    }

    func isPinned(_ key: String) -> Bool { set.pinned.contains(key) }
    func togglePin(_ key: String, _ song: Track? = nil) {
        change {
            if $0.pinned.contains(key) { $0.pinned.removeAll { $0 == key }; $0.pinnedSongs.removeAll { "song:\($0.key)" == key } } else { $0.pinned.append(key); if let song { $0.pinnedSongs.append(own(song)) } }
        }
    }

    var everySong: [Track] { once("songs") { (liked + playlists.flatMap(\.tracks) + set.collections.flatMap { imported[$0.id] ?? [] } + locals).unique(\.key) } }

    // MARK: - the library's lists

    func many(_ n: Int) -> String { n == 1 ? t("1 song") : tf("{0} songs", n) }
    /// Without the internet: only what plays from its first song to its last.
    private func whole(_ s: [Track]?) -> Bool { !cutOff || !(s ?? []).isEmpty && s!.allSatisfy { $0.localPath != nil || Offline.has($0.key) } }

    var libraryPlaylists: [LibItem] {
        once("playlists") {
            var out: [LibItem] = []
            if whole(liked) { out.append(LibItem(key: "liked", title: t("Liked Songs"), subtitle: many(liked.count), image: nil, place: .liked, group: 0, added: "9", icon: "heart.fill")) }
            for p in playlists where whole(p.tracks) { out.append(LibItem(key: "user:\(p.id)", title: p.name, subtitle: "\(p.author.isEmpty || p.author == "Me" ? t("Me") : p.author) · \(many(p.tracks.count))", image: p.cover, place: .mine(p.id), group: 0, added: p.created ?? "")) }
            for c in set.collections where !c.kind.isAlbum && whole(imported[c.id]) { out.append(shelfItem(c)) }
            return sorted(out)
        }
    }
    private func shelfItem(_ c: Kept) -> LibItem {
        let n = imported[c.id]?.count ?? 0
        let sub = c.kind.isAlbum ? c.owner.isEmpty ? t("Album") : "\(t("Album")) · \(c.owner)" : c.owner.isEmpty ? many(n) : n > 0 ? "\(c.owner) · \(many(n))" : c.owner
        return LibItem(key: "saved:\(c.id)", title: c.name, subtitle: sub, image: c.image ?? Presets.forId(c.id, c.name), place: .kept(c.id), group: c.kind.isAlbum ? 1 : 0, added: c.added ?? "", from: Service.of(c.kind), ai: c.kind.isAlbum ? Ai.says(imported[c.id] ?? [], album: c.id) : nil)
    }

    /// The saved albums, and every album your songs come from.
    var libraryAlbums: [LibItem] {
        once("albums") {
            let own = set.collections.filter(\.kind.isAlbum), have = Set(own.map { FromSongs.albumKey($0.name) }), hidden = set.hidden
            let found = FromSongs.of(everySong).filter { !have.contains($0.key) && !$0.isAway(hidden) && whole($0.songs) }.map { a -> (Int, LibItem) in
                let best = a.songs.first { $0.albumId != nil && $0.image != nil } ?? a.songs.first { $0.albumId != nil } ?? a.songs[0]
                let title = a.title, artist = a.artist
                let place: Place = best.albumId != nil && !cutOff ? .album(best.albumId!) : .named(title, artist: artist)
                return (a.songs.count, LibItem(key: a.name, title: title, subtitle: artist, image: a.songs.lazy.compactMap(Links.cover).first, place: place, group: 1, ai: Ai.says(a.songs, album: best.albumId)))
            }
            return sorted(own.filter { whole(imported[$0.id]) }.map(shelfItem) + found.sorted { ($1.0, $0.1.title.lowercased()) < ($0.0, $1.1.title.lowercased()) }.map(\.1))
        }
    }

    var libraryArtists: [LibItem] {
        once("artists") {
            var groups: [String: (Credit, Int)] = [:]
            for s in everySong {
                guard let c = s.everyone.first else { continue }
                let k = squash(c.name)
                if k.isEmpty { continue }
                let was = groups[k]
                groups[k] = (was.map { $0.0.id?.hasPrefix("UC") == true ? $0.0 : c.id?.hasPrefix("UC") == true ? c : $0.0 } ?? c, (was?.1 ?? 0) + 1)
            }
            return groups.map { k, g in LibItem(key: "artist:\(k)", title: g.0.name, subtitle: many(g.1), image: nil, place: g.0.id?.hasPrefix("UC") == true ? .artist(g.0.id!) : .namedArtist(g.0.name), group: 3, ai: Ai.artist(g.0.id)) }.sorted { $0.title.lowercased() < $1.title.lowercased() }
        }
    }

    private func sorted(_ l: [LibItem]) -> [LibItem] {
        switch set.libraryOrder { case "az": return l.sorted { $0.title.lowercased() < $1.title.lowercased() }; case "added": return l.enumerated().sorted { ($1.element.added, $0.offset) < ($0.element.added, $1.offset) }.map(\.element); default: return l }
    }
    /// What went in last: playlists, albums and kept things, the newest first.
    var libraryRecent: [LibItem] { once("recent") { Array(((libraryPlaylists + libraryAlbums).filter { !$0.added.isEmpty && $0.key != "liked" }.sorted { $0.added > $1.added } + libraryAlbums.filter(\.added.isEmpty)).prefix(60)) } }

    func pinnedItems() -> [LibItem] {
        let all = Dictionary((libraryPlaylists + libraryAlbums + libraryArtists).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        return set.pinned.compactMap { k in k.hasPrefix("song:") ? set.pinnedSongs.first { "song:\($0.key)" == k }.map { LibItem(key: k, title: $0.title, subtitle: $0.artist, image: Links.cover($0), place: nil, group: 4, song: $0) } : all[k] }
    }

    /// The songs of something in the library, if they're here.
    func songs(of p: Place?) -> [Track]? {
        switch p {
        case .liked: return liked
        case .local: return locals
        case .downloads: return offlineSongs()
        case .mine(let id): return playlists.first { $0.id == id }?.tracks
        case .kept(let id): return imported[id]
        case .named(let a, let b): return saved(from: a, b)
        case .mix(let title): return mix(title)?.tracks
        default: return nil
        }
    }
    func mix(_ title: String) -> Tile? { home.shelves.lazy.flatMap(\.items).first { $0.kind == .mix && $0.title == title } }

    /// What plays without the internet: the downloads, and after them what's whole in the cache.
    func offlineSongs() -> [Track] { _ = loads.version; return Offline.songs() + Cache.songs().filter { !Offline.has($0.key) } }
    /// It plays without the internet.
    func isHere(_ t: Track) -> Bool { t.localPath != nil || Local.better(t) != nil || Offline.has(t.key) || Yt.known(t).map(Cache.has) == true }
    /// A song that can't be had right now.
    func isAway(_ t: Track) -> Bool { cutOff && !isHere(t) }

    /// The songs of an album you saved, when its page can't be had.
    func saved(from album: String, _ artist: String) -> [Track] {
        let a = FromSongs.albumKey(album), b = FromSongs.albumKey(artist.before(","))
        return everySong.filter { s in FromSongs.albumKey(s.album) == a && (b.isEmpty || s.artist.split { $0 == "," || $0 == "&" }.contains { FromSongs.albumKey(String($0)) == b }) }
    }
    func findLocals() { work({ await OwnMusic.scan() }) { [self] r in let l = (try? r.get()) ?? []; if l != locals { locals = l; refresh(.local) } } }

    // MARK: - getting around

    private(set) var tab = MainTab.home
    var stacks: [MainTab: [Open]] = Dictionary(uniqueKeysWithValues: MainTab.allCases.map { ($0, []) })
    var top: Open? { stacks[tab]?.last }
    /// The player is up, over everything.
    var player = false { didSet { if !player, full { full = false } } }
    /// The player has the whole screen for itself.
    var full = false { didSet { if full != oldValue { Turn.to(full ? .allButUpsideDown : .portrait) } } }
    /// 0 the cover, 1 the lyrics, 2 what's next.
    var playerShows = 0
    /// The lyrics are all there is on the screen.
    var bare = false
    /// Where the finger holds the progress bar, in seconds: the lyrics go along.
    var scrub: Double?
    var sheet: Sheet?
    /// Tapped again, a tab goes back to its start, and then to the top.
    private(set) var upAgain = 0

    func pick(_ to: MainTab) {
        if to == tab { if stacks[to]!.isEmpty { upAgain += 1 } else { stacks[to] = [] } } else { tab = to }
        if to == .explore { loadExplore() }
    }

    func go(_ p: Place, image: String? = nil, name: String = "", from: String? = nil, tab to: MainTab? = nil) {
        player = false
        sheet = nil
        if let to { tab = to }
        if stacks[tab]!.last?.place == p { return }
        let o = Open(p)
        o.image = image; o.name = name; o.from = from
        load(o)
        stacks[tab]!.append(o)
    }
    func back() { if !stacks[tab]!.isEmpty { stacks[tab]!.removeLast() } }
    func show(_ s: Sheet) { sheet = s }

    func load(_ o: Open) {
        o.error = nil
        func show(_ title: String, _ sub: String, _ image: String?, _ songs: [Track], about: String = "", shelves: [Shelf] = []) { o.page = Page(title: title, subtitle: sub, about: about, image: image, songs: songs, shelves: shelves); o.loading = false }
        let part: Links.Progress = { a, b in DispatchQueue.main.async { o.progress = (a, b) } }
        switch o.place {
        case .liked: show(t("Liked Songs"), many(liked.count), nil, liked)
        case .local: show(t("Your own music"), many(locals.count), nil, locals)
        case .downloads: show(t("Offline songs"), t("Play without the internet"), nil, offlineSongs())
        case .releases:
            let items = news.found.map(\.tile)
            show(t("New music"), t("From the artists you follow"), nil, [], about: items.isEmpty ? t("Nothing yet. Follow artists with the bell on their page, and what they release shows up here.") : "", shelves: items.isEmpty ? [] : [Shelf(items: items, wrap: true)])
        case .mine(let id): if let p = playlists.first(where: { $0.id == id }) { show(p.name, p.author.isEmpty || p.author == "Me" ? t("Playlist") : p.author, p.cover, p.tracks, about: p.about) }
        case .mix(let title): if let m = mix(title) { show(m.title, m.subtitle, m.image, m.tracks, about: m.about) }
        case .kept(let id):
            guard let c = set.collections.first(where: { $0.id == id }) else { return }
            // What was there last time, at once; and what's there now, when it comes.
            if let s = imported[id], !s.isEmpty { o.page = Page(title: c.name, subtitle: c.owner, image: c.image, songs: s, kept: c) }
            fetch(o) { try await Links.open(Links.of(c), part) }
        case .album(let id): fetch(o) { try await Ytm.album(id) }
        case .playlist(let id): fetch(o) { try await Ytm.playlist(id, 1000) { p in DispatchQueue.main.async { if o.page == nil { o.page = p } } } }
        case .songs(let id, let artist): let title = tf("{0}: all songs", artist); fetch(o) { var p = try await Ytm.playlist(id, 1000); p.title = title; return p }
        case .artist(let id): fetch(o) { try await Ytm.artist(id) }
        case .browse(let id, let params, let asked):
            fetch(o) {
                var p = try await Ytm.browse(id, params)
                if p.title.isEmpty { p.title = asked; p.subtitle = "" } else { p.subtitle = asked == p.title ? "" : asked } // "Kanye West", "Albums"
                // A single row on its own page shows every tile.
                if p.shelves.count == 1 { p.shelves[0].wrap = true; if p.shelves[0].title == p.title || p.shelves[0].title == p.subtitle { p.shelves[0].title = "" } }
                return p
            }
        case .at(let url): if let l = Links.parse(url) { fetch(o) { try await Links.open(l, part) } }
        case .named(let album, let artist):
            let songs = saved(from: album, artist)
            if cutOff { return show(album, artist, songs.lazy.compactMap(Links.cover).first, songs) }
            fetch(o) {
                if let id = await Ytm.findAlbum(album, artist.before(","))?.id { return try await Ytm.album(id) }
                return Page(title: album, subtitle: artist, image: songs.lazy.compactMap(\.image).first, songs: songs) // not on YouTube Music: the songs you saved from it
            }
        case .namedArtist(let name): fetch(o) { guard let id = try await Ytm.theArtist(name)?.id else { throw other("YouTube Music doesn't have that artist") }; return try await Ytm.artist(id) }
        case .shelf, .setting: break
        }
        if let s = o.page?.songs.first { Yt.warm(s) }
    }

    private func fetch(_ o: Open, _ get: @escaping () async throws -> Page) {
        o.loading = true
        // A page grows out of what was tapped. What's on it comes in when it stands, not in the middle of that: both at once would stutter.
        let stands = o.from == nil ? Date() : Date().addingTimeInterval(0.5)
        work({
            let p = try await get(), left = stands.timeIntervalSinceNow
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
            return p
        }) { [self] r in
            o.loading = false
            o.progress = nil
            switch r {
            case .success(let p):
                if let c = p.kept, isKept(c.id), !p.songs.isEmpty {
                    let was = imported[c.id]
                    if was != p.songs { imported[c.id] = p.songs; saveImported() }
                    if let was { loads.follow(was, p.songs) }
                }
                for s in p.songs.prefix(2) { Yt.warm(s) }
                o.page = p
                if p.isArtist, p.allSongsId != nil { moreSongs(o, 100) } // (the page itself comes with five)
            case .failure(let e):
                Store.log("page: \(said(e))")
                if (o.page?.songs ?? []).isEmpty { o.error = Yield.why(e) }
            }
        }
    }

    /// Why a page isn't there, in words that help.
    private static func why(_ e: Error) -> String {
        guard let e = e as? Trouble else { return said(e).some ?? t("Couldn't be loaded") }
        if e.limited { return t("YouTube limits how much your connection may ask right now. Try again in a few minutes, or without a VPN.") }
        if e.isDown { return Net.proxied ? t("nothing came back through the proxy").capital : t("No internet right now. Try again in a moment.") }
        return e.plain.map { t($0).capital } ?? t(said(e))
    }

    /// More of an artist's songs, added to the ones that are there.
    private func moreSongs(_ o: Open, _ most: Int) {
        guard let id = o.page?.allSongsId, o.asked.all.insert("songs \(most)").inserted else { return }
        work({ try await Ytm.playlist(id, most).songs }) { r in if let s = try? r.get(), let p = o.page { var n = p; n.songs = (p.songs + s).unique { $0.youtubeId ?? $0.key }; o.page = n } }
    }

    /// The end of a row of tiles is near: the rest of it.
    func moreTiles(_ asked: Asked, _ s: Shelf, _ put: @escaping @MainActor (Shelf) -> Void) {
        guard let id = s.moreId, !s.wrap, let first = s.items.first else { return }
        let list = id.hasPrefix("VL")
        if first.kind != .track, list || id.hasPrefix("MPREb") || s.moreParams == nil && id.hasPrefix("UC") { return } // (that's a page of its own, not more of these)
        guard asked.all.insert("\(id) \(s.moreParams ?? "") \(s.title)").inserted else { return }
        work({ () -> ([Track], [Tile]) in list ? (try await Ytm.playlist(id, 100).songs, []) : ([], try await Ytm.browse(id, s.moreParams).shelves.flatMap(\.items)) }) { r in
            guard let (songs, tiles) = try? r.get() else { return }
            var n = s
            if first.kind == .track {
                let all = (first.tracks + songs + tiles.compactMap(\.song)).unique(\.key)
                n.items = all.enumerated().map { Tile.of($1, all, $0) }
            } else { n.items = (s.items + tiles.filter { $0.kind == first.kind }.map { var i = $0; if i.by.isEmpty { i.by = first.by }; return i }).unique { $0.id ?? $0.title } }
            put(n)
        }
    }

    func open(_ tile: Tile, from: String? = nil) {
        func at(_ p: Place) { go(p, image: tile.image, name: tile.title, from: from) }
        switch tile.kind {
        case .track: if tile.song.map({ stage.staysSilent($0) }) != true { stage.list(tile.tracks, tile.index, picked: true) }
        case .mix: at(.mix(tile.title))
        case .album: if let id = tile.id { at(.album(id)) }
        case .artist: if let id = tile.id { at(.artist(id)) }
        case .playlist: if let id = tile.id { at(.playlist(id)) }
        case .spotAlbum: if let id = tile.id { at(.at("spotify:album:\(id)")) }
        case .spotArtist: at(.namedArtist(tile.title))
        case .named: at(.named(tile.title, artist: tile.by))
        case .category: if let id = tile.id { at(.browse(id, params: tile.params, title: tile.title)) }
        }
    }
    func open(_ c: Credit) { if let id = c.id, id.hasPrefix("UC") { go(.artist(id), name: c.name) } else if !c.name.isEmpty { go(.namedArtist(c.name), name: c.name) } }
    func openAlbum(_ s: Track) { if let id = s.albumId { go(.album(id), image: Links.cover(s), name: s.album) } else if !s.album.isEmpty, s.album != "YouTube" { go(.named(s.album, artist: s.artist), image: Links.cover(s), name: s.album) } }

    /// The artist's photo, if it's known by now; asked for once.
    func face(_ artist: String) -> String? {
        let name = artist.trimmed.lowercased()
        if let f = faces[name] { return f }
        // (It takes a search: if there were many lately, it's for another time.)
        if !name.isEmpty, !cutOff, !facesAsked.contains(name), Yt.mayLookAside(), facesAsked.insert(name).inserted {
            // (Only the very artist: somebody else's face would be worse than none.)
            work({ await Ytm.findArtist(artist).flatMap { squash($0.title) == squash(artist) ? $0.image : nil } }) { [self] r in
                if let f = (try? r.get()) ?? nil { faces[name] = f; let all = faces; Store.save("artist-photos.json") { all.json } }
            }
        }
        return nil
    }

    /// Covers of songs that came without one.
    @ObservationIgnored private var coversAsked = Set<String>()
    private(set) var coversFound = 0
    func coverOf(_ t: Track) -> String? {
        if let c = Links.cover(t) { return c }
        _ = coversFound
        if let id = t.spotifyId, !cutOff, coversAsked.insert(id).inserted { work({ try await Links.findCover(id) }) { [self] r in if ((try? r.get()) ?? nil) != nil { coversFound += 1 } } }
        return nil
    }

    // MARK: - Home and Explore

    func buildHome(_ seed: UInt64 = UInt64(Store.today)) {
        // Made from the library, so not before that's there: it would come out empty, and be kept like that.
        if homeBusy || cutOff || !ready { return }
        homeBusy = true
        let h = heard, l = liked, r = set.taste, library = playlists.flatMap(\.tracks) + set.collections.flatMap { imported[$0.id] ?? [] }, at = Date()
        func finish() {
            work({ Store.settle(); return try await Home.build(h, l, library, r, seed: seed) }) { [self] got in
                homeBusy = false
                Store.log("home: built in \(Int(Date().timeIntervalSince(at) * 1000)) ms")
                switch got {
                case .success(let n): home = n; Store.save("home-yield.json") { n.json }; arrange()
                case .failure(let e): if home.shelves.isEmpty { Store.log("home: \(said(e))") } else { fail(t("Couldn't refresh Home"), e) }
                }
            }
        }
        // With nothing there yet, what's quick to find shows first, and the rest a little later.
        if !home.shelves.isEmpty { return finish() }
        work({ try await Home.build(h, l, library, r, seed: seed, quick: true) }) { [self] first in
            if let n = try? first.get(), !n.shelves.isEmpty { home = n; arrange() }
            Store.log("home: the first rows after \(Int(Date().timeIntervalSince(at) * 1000)) ms")
            finish()
        }
    }

    @ObservationIgnored private var charts: Explore.Charts?
    private(set) var explore = Explore.Shown()
    private(set) var exploreBusy = false
    private(set) var exploreFailed = false
    @ObservationIgnored let exploreAsked = Asked()
    private(set) var hot: [Track] = []
    private(set) var hotId = ""
    private(set) var hotBusy = false
    @ObservationIgnored private var had: [String: (Date, [Track])] = [:]

    func loadExplore() {
        if hot.isEmpty, !hotBusy { loadHot() }
        let country = Explore.country(set.taste.charts)
        if exploreBusy || charts.map({ $0.country == country && Store.seconds - $0.built < 3 * 3600 }) == true { return }
        exploreBusy = true
        let old = charts
        Task {
            let was = old != nil ? old! : await Task.detached { Explore.Charts.read(Store.load("explore-yield.json")) }.value
            if old == nil, !was.isEmpty { charts = was; arrange() }
            if was.country == country, Store.seconds - was.built < 3 * 3600 { exploreBusy = false; return }
            let new = await Task.detached { await Explore.fetch(country, was) }.value
            exploreBusy = false
            exploreFailed = new.isEmpty
            if !new.isEmpty { charts = new; Store.save("explore-yield.json") { new.json }; arrange() }
        }
    }
    func arrange() {
        hot = hot.filter { !Not.rules.song($0) && !Ai.hides($0) }
        guard let d = charts else { return }
        let h = heard, m = home
        work({ Explore.arrange(d, h, m) }) { [self] r in if let e = try? r.get() { explore = e; exploreAsked.all = [] } }
    }
    func putRow(_ at: Int, _ new: Shelf) { if explore.rows.indices.contains(at), explore.rows[at].title == new.title { var n = new; n.items = new.items.filter { !Not.rules.tile($0) }; explore.rows[at] = n } }

    func loadHot(_ id: String? = nil) {
        if let id { change { $0.hotList = id } }
        let list = Explore.LISTS.first { $0.id == set.hotList } ?? explore.lists[0]
        hotId = list.id
        if let (at, songs) = had[list.id], Date().timeIntervalSince(at) < 2 * 3600 { hot = songs; hotBusy = false; return }
        hotBusy = true
        let rules = set.taste
        work({ try await Links.embedSongs(list.playlist).filter { rules.allows($0) } }) { [self] r in
            let songs = (try? r.get()) ?? []
            if !songs.isEmpty { had[list.id] = (Date(), songs) } // (one that failed is asked for again)
            if hotId == list.id { hot = songs; hotBusy = false }
        }
    }
    func openHot() { if let l = Explore.LISTS.first(where: { $0.id == hotId }) { go(.at("spotify:playlist:\(l.playlist)"), name: t(l.name)) } }

    // MARK: - not interested

    @ObservationIgnored private var tasteJob: Task<Void, Never>?
    func tasteChanged(_ after: Double = 1.5) { tasteJob?.cancel(); tasteJob = later(after) { [self] in buildHome(UInt64.random(in: 0 ... .max)) } }

    /// Goes up when something is turned down, or allowed again.
    private(set) var turned = 0
    func notInterested(_ e: Not.Entry) {
        let before = home
        Not.add(e)
        turned += 1
        if e.kind == .style { change { $0.taste.styles[e.key] = nil } }
        dropTurnedDown()
        let said: String
        switch e.kind {
        case .song: said = tf("“{0}” won't be picked for you again", e.shown)
        case .album: said = tf("Nothing from “{0}” will be picked for you", e.shown)
        case .artist, .style: said = tf("No more {0} in your picks", e.shown)
        case .tile: said = tf("“{0}” won't show up again", e.shown)
        }
        // An artist or a whole type of music leaves gaps: the mixes are filled up again.
        if e.kind == .artist || e.kind == .style { tasteChanged(7) }
        offer("\(said)  ·  \(t("Undo"))") { [self] in home = before; allowAgain(e) }
    }
    func allowAgain(_ e: Not.Entry) {
        Not.remove(e)
        turned += 1
        if e.kind == .artist || e.kind == .style { tasteChanged(4) } else { tasteJob?.cancel() }
        arrange()
        done(tf(e.kind == .artist || e.kind == .style ? "{0} can be picked again" : "“{0}” can be picked again", e.shown))
    }
    func allowAll() { Not.clear(); turned += 1; tasteChanged() }
    func setStyle(_ style: String, _ state: String) {
        change { $0.taste.styles[style] = state == "more" || state == "less" ? state : nil }
        let e = Not.Entry(kind: .style, key: style, name: style)
        if state == "never" { Not.add(e) } else if Not.rules.style(style) { Not.remove(e) }
        turned += 1
        tasteChanged()
    }
    private func dropTurnedDown() {
        let r = Not.rules
        home.shelves = home.shelves.map { s in
            if s.title == "Recently played" { return s }
            var n = s
            n.items = s.items.filter { !r.tile($0) }.map { i in if i.kind != .mix { return i }; var m = i; m.tracks = i.tracks.filter { !r.song($0) && !Ai.hides($0) }; return m }
            return n
        }.filter { !$0.items.isEmpty }
        arrange()
        deck.dropTurnedDown(r)
    }

    // MARK: - what's made with AI

    /// Goes up as soon as something is known about it that wasn't.
    private var aiRound = 0
    @ObservationIgnored private var aiJob: Task<Void, Never>?
    /// YouTube says that something on the screen is made with AI: it's marked, and leaves what's picked for you. (Several at a time: they come one after the other.)
    private func aiFound() {
        if aiJob != nil { return }
        aiJob = later(0.3) { [self] in aiJob = nil; aiRound += 1; shelves += 1; if Ai.hidesAny { dropTurnedDown(); deck.passOver() } }
    }
    private func aiChanged() { Ai.wants(set.taste); aiRound += 1; shelves += 1; had = [:]; if !hot.isEmpty { loadHot() }; dropTurnedDown() }
    /// Who says that it's made with AI, if that's to be shown.
    func ai(_ s: Track) -> Ai.Says? { aiRound >= 0 && set.taste.aiTag ? Ai.says(s) : nil }
    func ai(_ i: Tile) -> Ai.Says? { aiRound >= 0 && set.taste.aiTag ? Ai.says(i) : nil }
    func ai(_ i: LibItem) -> Ai.Says? { set.taste.aiTag ? i.ai ?? i.song.flatMap { ai($0) } : nil }
    /// It's made with AI, and that's to be hidden: it's gray, and doesn't play.
    func silent(_ s: Track) -> Bool { aiRound >= 0 && set.taste.aiHide && Ai.says(s) != nil }
    func silent(_ i: Tile) -> Bool { aiRound >= 0 && set.taste.aiHide && Ai.says(i) != nil }
    func silent(_ i: LibItem) -> Bool { aiRound >= 0 && set.taste.aiHide && (i.ai != nil || i.song.map { Ai.says($0) != nil } == true) }
    func notAi(_ s: Track) { let what = Ai.fine(s); offer("\(t("The AI tag is gone"))  ·  \(t("Undo"))") { Ai.fine(what, false) } }
    /// What's on the screen was searched for or opened, and isn't only there because it's yours: YouTube is asked about that first.
    var lookedFor: Bool {
        guard let p = top?.place else { return tab == .explore || tab == .search && !searchMine }
        switch p { case .liked, .local, .downloads, .mine, .kept, .shelf: return false; default: return true }
    }
    /// How far the asking is, in words.
    var aiSoFar: String {
        let n = Ai.soFar()
        return aiRound < 0 || n.asked == 0 ? "" : tf("{0} songs asked about so far, {1} have the label.", n.asked, n.made) + (n.wait.map { " " + tf("Yield asks slowly: it goes on in {0} min.", $0) } ?? "")
    }

    // MARK: - search

    private(set) var query = ""
    /// In the library instead of everywhere.
    var searchMine = false
    /// 0 all, 1 songs, 2 artists, 3 albums, 4 playlists.
    var searchKind = 0
    private(set) var foundSongs: [Track] = []
    private(set) var foundTiles: [Tile] = []
    /// What's made with AI is shown all the same, for this search.
    var searchAi = false
    /// What was found, without what's made with AI if that's to stay out.
    var shownSongs: [Track] { aiRound < 0 || searchAi || !set.taste.aiHide ? foundSongs : foundSongs.filter { !Ai.hides($0) } }
    var shownTiles: [Tile] { aiRound < 0 || searchAi || !set.taste.aiHide ? foundTiles : foundTiles.filter { !Ai.hides($0) } }
    private(set) var searchBusy = false
    /// Why something is missing: YouTube limits how much is asked (true), or it didn't answer (false). nil: nothing is.
    private(set) var searchLimited: Bool?
    /// The words that were looked for last, and the ones whose songs are here.
    @ObservationIgnored private var asked = ""
    @ObservationIgnored private var answered = ""
    /// The words everything was asked for, not just the songs.
    @ObservationIgnored private var whole = ""
    @ObservationIgnored private var searchJob: Task<Void, Never>?

    func search(_ q: String, now: Bool = false) {
        query = q
        searchJob?.cancel()
        let want = q.trimmed
        if want.isEmpty { foundSongs = []; foundTiles = []; searchBusy = false; searchLimited = nil; asked = ""; answered = ""; whole = ""; return }
        // A pasted link is opened instead.
        if Links.parse(want) != nil { searchBusy = false; return }
        // (Back at what it was, before anything else was asked for.)
        // (Asked for again when a part of it wasn't answered.)
        if want == asked, want == whole, !(now && searchLimited != nil) { searchBusy = answered != want; return }
        if now, searchLimited != nil { Questions.knock(Searches.AGAIN) }
        searchBusy = true
        searchLimited = nil
        let low = want.lowercased()
        searchJob = Task {
            if !now { try? await Task.sleep(for: .milliseconds(380)); if Task.isCancelled { return } }
            asked = want
            whole = ""
            searchAi = false
            async let rest: Void = searchRest(want, low, now)
            let got = await Task.detached { () -> Result<[Track], Error> in do { return .success(try await Ytm.lately("songs \(low)", { !$0.isEmpty }) { try await Ytm.searchSongs(want) }) } catch { return .failure(error) } }.value
            if case .failure(let e) = got { silent(e, want) }
            if asked == want { foundSongs = (try? got.get()) ?? []; answered = want; if query.trimmed == want { searchBusy = false }; lookCloser(want) }
            await rest
        }
    }
    /// Whoever is still typing doesn't need the rest: artists, albums and playlists, and a closer look at the songs. That's most of the questions of a search.
    private func searchRest(_ want: String, _ low: String, _ now: Bool) async {
        if !now { try? await Task.sleep(for: .milliseconds(450)) }
        if Task.isCancelled || asked != want { return }
        whole = want
        have = []
        newTiles = false
        lookCloser(want)
        await tab(want)
    }
    /// Which tabs were asked for (0 all, 1 songs, 2 artists, 3 albums, 4 playlists), and whether the tiles are this search's already.
    @ObservationIgnored private var have = Set<Int>()
    @ObservationIgnored private var newTiles = false
    func pickKind(_ k: Int) { searchKind = k; if !whole.isEmpty, whole == query.trimmed { let want = whole; Task { await tab(want) } } }
    /// Asks for what the open tab shows, if it isn't here yet: a bit of everything for "All", and more of it for a single kind.
    private func tab(_ want: String) async {
        let k = min(max(searchKind, 0), 4)
        if !have.insert(k).inserted { return }
        // (Songs are here already. What was found for other words isn't shown later.)
        if k == 1 { if !newTiles { foundTiles = [] }; return }
        let kinds: [TileKind] = [.artist, .album, .playlist], what = ["all", "", "artists", "albums", "playlists"][k], low = want.lowercased()
        let got = await Task.detached { () -> Result<[Tile], Error> in
            do { return .success(try await Ytm.lately("\(what) \(low)", { !$0.isEmpty }) { () -> [Tile] in if k == 0 { return try await Ytm.searchAll(want) }; return try await Ytm.search(want, kinds[k - 2]) }) } catch { return .failure(error) }
        }.value
        if whole != want { return }
        let old = newTiles ? foundTiles : [], found = try? got.get()
        newTiles = true
        if case .failure(let e) = got { silent(e, want); have.remove(k) }
        // (All there is of a kind doesn't give way to a few of it.)
        foundTiles = kinds.enumerated().flatMap { n, kind in (found != nil && (k == n + 2 || k == 0 && !have.contains(n + 2)) ? found! : old).filter { $0.kind == kind } }
    }
    /// The songs are here, and the typing rests.
    private func lookCloser(_ want: String) {
        if whole != want || answered != want { return }
        for x in foundSongs.prefix(2) { Yt.warm(x) }
        for x in foundSongs.prefix(12).reversed() { Ai.look(x, true) }
    }
    /// Nothing answered: that's something else than nothing found.
    private func silent(_ e: Error?, _ want: String) { if let e, asked == want { Store.log("search: \(said(e))"); searchLimited = searchLimited == true || (e as? Trouble)?.limited == true } }
    /// What your library has for it.
    func mine(_ q: String) -> [Track] {
        let words = q.lowercased().words
        return words.isEmpty ? [] : everySong.filter { s in let all = "\(s.title) \(s.artist) \(s.album)".lowercased(); return words.allSatisfy { all.contains($0) } }
    }
    /// Something was picked: remembered under the empty field.
    func remember(_ i: Tile) {
        let new = i.kind == .track && i.song != nil ? Tile.of(i.song!, [i.song!], 0) : i
        change { $0.recentTiles = Array(([new] + $0.recentTiles.filter { $0.key != new.key && $0.title + $0.subtitle != new.title + new.subtitle }).prefix(25)) }
    }
    func remember(words q: String) { let q = q.trimmed; if q.isEmpty { return }; change { $0.recentSearches = Array(([q] + $0.recentSearches.filter { $0.lowercased() != q.lowercased() }).prefix(12)) } }

    // MARK: - importing

    func bringIn(_ text: String) {
        guard let link = Links.parse(text) else { return tell(t("That isn't a link Yield knows")) }
        // (A shared link can be what starts Yield. What's saved is read first: the new list goes in beside it, not over it.)
        if !ready { later(0.1) { [self] in bringIn(text) }; return }
        let n = working(tf("Importing: {0}", t(link.describe))), o = Open(.at(text.trimmed))
        o.loading = true
        player = false
        sheet = nil
        tab = .library
        stacks[.library]!.append(o)
        work({ try await Links.open(link) { a, b in DispatchQueue.main.async { o.progress = (a, b); MainActor.assumeIsolated { app.progress(n, nil, Double(a) / Double(max(b, 1))) } } } }) { [self] r in
            drop(n)
            o.loading = false
            o.progress = nil
            switch r {
            case .success(let p):
                o.page = p
                if let c = p.kept, !p.isArtist, !isKept(c.id) {
                    keep(c, p.songs)
                    done(tf("Added “{0}” to your library", c.name))
                    if set.importCheck { check(c.name, p.songs, quietly: true) }
                } else if p.songs.count == 1, p.kept == nil { stage.list(p.songs, 0) }
            case .failure(let e): o.error = Yield.why(e); fail(t("Couldn't open that link"), e)
            }
        }
    }

    private(set) var doubts: [Doubt] = []
    private(set) var doubtNote = ""

    /// Looks the songs up on YouTube one after the other. With doubts, a notice offers to go through them.
    func check(_ name: String, _ songs: [Track], quietly: Bool) {
        let all = Array(songs.filter { $0.localPath == nil && ($0.spotifyId != nil || $0.youtubeId == nil) && !$0.title.isBlank && !(quietly && Yt.known($0) != nil) }.unique(\.key).prefix(quietly ? 400 : 5000))
        if all.isEmpty { if !quietly { done(t("Nothing to check: these songs come straight from YouTube Music")) }; return }
        let n = quietly ? 0 : working(tf(all.count > Yt.SEARCHES ? "Checking “{0}” slowly, so YouTube keeps answering" : "Checking “{0}”", name)), failed = Guarded(0), did = Guarded(0), refused = Guarded(false)
        work({
            await each(all, atOnce: quietly ? 1 : 2) { s -> (Track, Yt.Review)? in
                // (Not all at once: whoever searches too much isn't answered any more, and then songs don't play either.)
                if !refused.value, await !Yt.maySearch() { refused.value = true }
                if refused.value || failed.value > 8 { return nil }
                do {
                    let r = try await Yt.review(s)
                    if quietly { try? await Task.sleep(for: .milliseconds(150)) } else { let k = did.with { $0 += 1; return $0 }; await MainActor.run { app.progress(n, nil, Double(k) / Double(all.count)) } }
                    return (s, r)
                } catch { failed.with { $0 += 1 }; return nil }
            }.compactMap { $0 }
        }) { [self] r in
            if !quietly { drop(n) }
            let new = ((try? r.get()) ?? []).compactMap { s, a in a.doubt.map { Doubt(s, $0, Array(a.others.prefix(5)), a.id) } }
            if new.isEmpty { if !quietly { if refused.value { fail(t("Couldn't check all of the songs"), Trouble.refused) } else { done(tf("All {0} songs look right", all.count)) } }; return }
            doubts = new
            doubtNote = new.count == 1 ? tf("1 of the {0} songs in “{1}” may not be the right one.", all.count, name) : tf("{0} of the {1} songs in “{2}” may not be the right ones.", new.count, all.count, name)
            if quietly { offer(new.count == 1 ? t("1 imported song may be the wrong one. Check it?") : tf("{0} imported songs may be the wrong ones. Check them?", new.count)) { [self] in sheet = .review } } else { sheet = .review }
        }
    }
    func settle(_ d: Doubt, _ video: String?) {
        d.settled = true
        if let video { Yt.choose(d.song.key, video); d.pick = video }
        if doubts.allSatisfy(\.settled) { sheet = nil; done(t("All checked")) }
    }

    func findOthers(_ s: Track) {
        let w = Wrong(s)
        sheet = .wrong(w)
        work({ try await Yt.choices(s) }) { r in w.busy = false; w.choices = (try? r.get()) ?? [] }
    }
    func choose(_ w: Wrong) {
        sheet = nil
        guard let video = w.pick else { return }
        Yt.choose(w.song.key, video)
        done(tf("“{0}” plays that one from now on", w.song.title))
        if deck.current?.key == w.song.key { deck.start(w.song, 0, false) }
    }

    // MARK: - colors

    @ObservationIgnored private var moods: [String: Mood] = [:]
    private(set) var mood: Mood?
    /// Which cover the colors are from.
    private(set) var moodOf = ""
    @ObservationIgnored private var moodAsked = ""

    /// The picture the background takes its colors from: the page's, else the playing song's.
    func backdrop(_ url: String?) {
        var u = url.map { $0.hasPrefix("dots:") ? $0.after("|", or: "") : $0 } ?? ""
        if u.isEmpty || Covers.isDrawn(u) { u = stage.current.flatMap(coverOf) ?? "" }
        if u == moodAsked { return }
        moodAsked = u
        if u.isEmpty { mood = nil; moodOf = ""; return }
        // Until its colors are known, the last one's stay.
        if let m = moods[u] { mood = m; moodOf = u; return }
        work({ await Covers.moodOf(u) }) { [self] r in
            guard let m = (try? r.get()) ?? nil else { return }
            if moods.count > 60 { moods = [:] }
            moods[u] = m
            if moodAsked == u { mood = m; moodOf = u }
        }
    }

    /// A tile's picture, drawn the way Settings, Covers says.
    func picture(_ url: String) -> String {
        if !Covers.isDrawn(url) { return url }
        func hue() -> String { Presets.num(mood?.hue ?? -1) }
        if url.hasPrefix("dots:") {
            let from = (set.mixOwn ? set.mixImage : nil) ?? url.after("|", or: "")
            if !set.mixDots, !from.isEmpty { return from }
            return "dots:\(set.mixDynamic ? hue() : String(url.dropFirst(5)).before("|"))|\(from)"
        }
        if url.hasPrefix("genre:") { return "genre:\(set.genreDots ? 1 : 0)\(set.genreIcons ? 1 : 0)|\(set.genreDynamic ? hue() : "")|\(url.dropFirst(6))" }
        if let p = Presets.parts(url) { return "wave:\(p.style):\(set.listDynamic ? hue() : Presets.num(p.hue)):\(set.listDots ? 1 : 0)" }
        return url
    }
}
