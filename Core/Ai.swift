// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// Which songs are made with AI. Yield doesn't guess: a song is when YouTube labels it so ("Made with AI", since October 2026). YouTube is
/// asked song by song, for nothing but the label, slowly and once: every answer is kept. Until it's this song's turn, it counts as one if
/// three others of the artist have the label (or two on the same album) and not a single one is known without it. YouTube only says it for
/// one song at a time, so what's asked is chosen well: first what was searched for or opened, and one song of every artist before a second
/// one. A list people keep by hand (ai-artists.json) counts only when that's wanted: it can be wrong. The same rules, and the same file, as
/// in every Yield.
enum Ai {
    private static let FILE = "ai-songs.json"
    /// The list as it's now, for the ones that don't update Yield.
    private static let LIST = "https://raw.githubusercontent.com/YesD3v/Yield/main/assets/ai-artists.json"
    /// YouTube Music's phone app is the one that gets the label.
    private static let CLIENT = "9.50.51"
    private static let AGENT = "com.google.android.apps.youtube.music/9.50.51 (Linux; U; Android 16) gzip"
    private static let ONLY = "currentVideoEndpoint.watchEndpoint.videoId,playerOverlays.playerOverlayRenderer.subtitleBadges.musicInlineBadgeRenderer(label,onTap.elementsCommand.showActionSheetCommand.sheetId)"
    /// This many questions in this time (seconds) at most: whoever asks YouTube too much is turned away, and then songs don't play.
    static let MOST = 90
    /// Of those, for songs that are only in sight because they're yours: the rest is for what's looked for.
    static let OWN = 30
    private static let IN = 1800.0
    /// Looked at again after so many days: YouTube still puts its labels on older songs.
    static let AGAIN = 30
    /// Songs without a label that are remembered.
    private static let KEPT = 6000

    /// Who says that a song is made with AI.
    enum Says: Hashable, Sendable {
        /// `others`: it says so about the artist's other songs.
        case youTube, others, list
        var why: String { switch self { case .youTube: "Made with AI, says YouTube"; case .others: "YouTube labels this artist's other songs as AI"; case .list: "On a list of artists who use AI" } }
    }

    /// A song YouTube has labeled, and whose it is.
    struct Made { let artist: String?; let name: String; let album: String? }

    /// (The same in every version of Yield: these are kept.)
    static func hash(_ s: String) -> UInt64 { s.utf8.reduce(0xcbf29ce484222325) { ($0 ^ UInt64($1)) &* 0x100000001b3 } }
    /// Whoever made a song, by their name.
    static func byName(_ t: Track) -> UInt64 { hash("by \(t.primaryArtist.lowercased())") }

    /// What's known.
    struct Known {
        private(set) var made: [String: Made] = [:]
        /// The ones without a label, and the day they were asked for. (As numbers: there are many.)
        private(set) var not: [UInt64: Int] = [:]
        /// How many of those each artist and each album has. (Artists by their name as well: not every song knows their channel.)
        private(set) var none: [UInt64: Int] = [:]
        /// What somebody said isn't: songs, and channels of artists.
        var fine = Set<String>()
        private var artists: [String] = []
        /// The day the list was last fetched.
        var listed = 0
        /// Whether the list counts.
        private(set) var wanted = false
        /// How many labeled songs each artist and each album has, and artists by their name.
        private var all: [UInt64: Int] = [:], names: [String: Int] = [:]
        /// The list, as soon as it's wanted.
        private var list = Set<UInt64>()
        private var own: () -> [String] = { [] }

        init(_ j: Json = .none, own: @escaping () -> [String] = { [] }) {
            self.own = own
            for (k, v) in j["made"].map { made[k] = Made(artist: v["artist"].str, name: v["name"].str ?? "", album: v["album"].str) }
            func numbers(_ name: String) -> [UInt64: Int] { Dictionary(j[name].map.compactMap { k, v in UInt64(k).flatMap { n in v.int.map { (n, $0) } } }, uniquingKeysWith: { $1 }) }
            not = numbers("not")
            none = numbers("none")
            fine = Set(j["fine"].strings)
            artists = j["artists"].strings
            listed = j["listed"].int ?? 0
            for m in made.values { count(m) }
        }
        var json: Json {
            func numbers(_ m: [UInt64: Int]) -> Json { .object(.init(m.keys.map(String.init), m.values.map { .whole(Int64($0)) })) }
            let songs = Json.object(.init(Array(made.keys), made.values.map { obj(["artist": $0.artist, "name": $0.name, "album": $0.album]) }))
            return obj(["made": songs, "not": numbers(not), "none": numbers(none), "fine": Array(fine), "artists": artists, "listed": listed])
        }

        private mutating func count(_ m: Made) {
            for a in [m.artist, m.album].compactMap({ $0 }) { all[hash(a), default: 0] += 1 }
            names[m.name.lowercased(), default: 0] += 1
        }
        mutating func want(_ on: Bool) { wanted = on; list = on ? Set((artists.isEmpty ? own() : artists).map(Ai.hash)) : [] }
        mutating func relist(_ new: [String]) { artists = new; want(wanted) }

        /// Labeled songs of an artist or an album, and the ones without a label.
        func songs(_ id: String) -> (yes: Int, no: Int) { let k = hash(id); return (all[k] ?? 0, none[k] ?? 0) }
        /// The same for whoever made a song.
        func who(_ t: Track) -> (yes: Int, no: Int) {
            if let n = t.artistId.map(songs), n != (0, 0) { return n }
            return (names[t.primaryArtist.lowercased()] ?? 0, none[byName(t)] ?? 0)
        }

        /// An album is, when all that's known of it is. (Of a single there's only one song.)
        func album(_ id: String, single: Bool) -> Bool { let n = songs(id); return !fine.contains(id) && n.yes >= (single ? 1 : 2) && n.no == 0 }
        func artist(_ id: String?) -> Says? {
            guard let id, !fine.contains(id) else { return nil }
            // (One song without the label is enough, and the others only count for themselves.)
            let n = songs(id)
            return n.yes >= 3 && n.no == 0 ? .others : onList(id)
        }
        func named(_ name: String) -> Bool { (names[name.lowercased()] ?? 0) >= 3 }
        private func onList(_ id: String) -> Says? { wanted && list.contains(hash(id)) ? .list : nil }

        func song(_ t: Track, _ video: String?) -> Says? {
            if [t.key, video, t.artistId].contains(where: { id in id.map { fine.contains($0) } == true }) { return nil }
            if made[video ?? t.key] != nil { return .youTube }
            // YouTube was asked, and has no label for it: then nothing is concluded from others.
            if let video, not[hash(video)] != nil { return t.artistId.flatMap(onList) }
            // Two on one album are enough, if they're by the same artist: others may be on it too.
            if let a = t.artistId.map(songs), let b = t.albumId.map(songs), a.yes >= 2, a.no == 0, b.yes >= 2, b.no == 0 { return .others }
            return artist(t.artistId)
        }

        /// Whether YouTube has to be asked about this one: not when it's known, nor when the artist's other songs say enough.
        func asks(_ video: String, _ t: Track, _ today: Int) -> Bool {
            let n = who(t)
            if n.yes == 0 && n.no >= 3 || n.yes >= 5 && n.no == 0 { return false }
            return made[video] == nil && (not[hash(video)].map { today - $0 >= AGAIN } ?? true)
        }

        /// Remembers an answer. True if there's something to hide or to mark now.
        mutating func learn(_ t: Track, _ video: String, _ ai: Bool, _ today: Int) -> Bool {
            if ai {
                let m = Made(artist: t.artistId, name: t.primaryArtist, album: t.albumId)
                not[hash(video)] = nil
                if made.updateValue(m, forKey: video) == nil { count(m) }
                return true
            }
            if not.count >= KEPT { let old = not.values.sorted()[KEPT / 4]; not = not.filter { $0.value > old } }
            // (Asked for again after a month, it isn't counted twice.)
            if not.updateValue(today, forKey: hash(video)) == nil { for a in [t.artistId, t.albumId].compactMap({ $0.map(Ai.hash) }) + [byName(t)] { none[a, default: 0] += 1 } }
            return false
        }
        /// (For pictures.)
        mutating func pretend(_ t: Track, _ video: String) { let m = Made(artist: nil, name: "", album: t.albumId); count(m); made[video] = m }
    }

    // MARK: - what the rest of Yield asks

    private static let known = Guarded(Known())
    /// Reads the list that came with the app.
    static var file: () -> Data? = { nil }
    /// Told when something turned out to be made with AI.
    static var found: () -> Void = {}
    private(set) static var hidesAny = false
    private(set) static var tags = false
    private static var on: Bool { hidesAny || tags }

    private static func names(_ j: Json) -> [String] { j["artists"].strings }
    static func open() {
        var k = Known(Store.load(FILE)) { file().flatMap { try? Json.parse($0) }.map(names) ?? [] }
        known.with { k.want($0.wanted); $0 = k }
    }
    /// What's wanted, from the settings.
    static func wants(_ s: Taste) { hidesAny = s.aiHide; tags = s.aiTag; known.with { if $0.wanted != s.aiList { $0.want(s.aiList) } } }

    /// The video that plays for a song, if that's known.
    private static func video(_ t: Track) -> String? { Yt.known(t) ?? t.youtubeId }

    /// Who says that this song is made with AI, if anybody does.
    static func says(_ t: Track) -> Says? { if t.localPath != nil { return nil }; let v = video(t); return known.with { $0.song(t, v) } }
    /// Whether it stays out of Search, Explore, Home, mixes and radio; where it's shown all the same it's gray, and it doesn't play.
    static func hides(_ t: Track) -> Bool { hidesAny && says(t) != nil }

    /// Nearly all of these songs are, or all that's known of the album is.
    static func says(_ songs: [Track], album: String?) -> Says? {
        let made = songs.compactMap { says($0) }
        if let first = made.first, made.count * 4 >= songs.count * 3 { return first }
        return album.map { a in known.with { $0.album(a, single: false) } } == true ? .youTube : nil
    }
    /// Whether an artist is: YouTube labels all it knows of theirs, or they're on the list.
    static func artist(_ id: String?) -> Says? { known.with { $0.artist(id) } }

    /// The same for an artist, an album or a song on a tile.
    static func says(_ i: Tile) -> Says? {
        switch i.kind {
        case .track: return i.song.flatMap { says($0) }
        case .artist, .spotArtist: return artist(i.id)
        case .album, .spotAlbum, .named:
            let by = (i.by.isEmpty ? i.subtitle : i.by).without(prefix: "Album · ").without(prefix: "Single · ").without(prefix: "EP · ").before(" · "), single = i.subtitle.contains("Single")
            return known.with { k in i.id.map { k.album($0, single: single) } == true || k.named(by) } ? .youTube : nil
        default: return nil
        }
    }
    static func hides(_ i: Tile) -> Bool { hidesAny && says(i) != nil }

    /// Somebody knows better: this one isn't made with AI. Gives what was meant: the artist, if it's about all of theirs; else only the song.
    static func fine(_ t: Track) -> String {
        let v = video(t), what = v.flatMap { v in known.with { $0.made[v] != nil } ? v : nil } ?? t.artistId ?? t.key
        fine(what, true)
        return what
    }
    static func fine(_ what: String, _ isnt: Bool) { known.with { k -> Void in if isnt { k.fine.insert(what) } else { k.fine.remove(what) } }; save(); found() }
    private static func save() { Store.save(FILE) { known.value.json } }

    /// (For pictures: these are made with AI, whatever anybody says. It isn't kept.)
    static func pretend(_ t: Track) { let v = video(t) ?? t.key; line.with { $0.seen.insert(v) }; known.with { $0.pretend(t, v) } }

    // MARK: - asking YouTube

    struct Wait { let video: String, song: Track, lookedFor: Bool }

    /// The songs that are still to be asked about.
    struct Line {
        /// The newest first.
        var waiting: [Wait] = []
        /// Asked for, or on the way, since Yield was started.
        var seen = Set<String>()
        /// When the last questions were, and whether they were for something that was looked for.
        var asked: [(at: Double, lookedFor: Bool)] = []
        /// Whose songs are being asked about right now: what comes of it may save the next question.
        var flying = Set<UInt64>()
        var atIt = 0
        /// YouTube said no: not before then.
        var notBefore = 0.0

        /// Whether anything may be asked now.
        mutating func open(_ lookedFor: Bool, _ now: Double) -> Bool {
            asked.removeAll { now - $0.at > IN }
            return asked.count < MOST && !Questions.crowded && (lookedFor || asked.filter { !$0.lookedFor }.count < OWN) && now >= notBefore && !Net.gone
        }

        /// The song that's asked about next: what was looked for before the rest, and somebody new before somebody's second one.
        mutating func next(_ k: Known, _ now: Double, _ today: Int) -> Wait? {
            let every = open(true, now), own = open(false, now)
            waiting = waiting.filter { w in
                // What there's no room for is let go of, for another time.
                let room = w.lookedFor ? every : own
                if !room { seen.remove(w.video) }
                return room && k.asks(w.video, w.song, today)
            }
            func rank(_ w: Wait) -> Int { (w.lookedFor ? 0 : 2) + (k.who(w.song) == (0, 0) ? 0 : 1) }
            var best: (at: Int, rank: Int)?
            for (i, w) in waiting.enumerated() where !flying.contains(byName(w.song)) { let r = rank(w); if r < best?.rank ?? .max { best = (i, r) } }
            guard let best else { return nil }
            let w = waiting.remove(at: best.at)
            asked.append((now, w.lookedFor))
            flying.insert(byName(w.song))
            return w
        }
        /// Lets go of what's still waiting, for another time.
        mutating func giveUp() { for w in waiting { seen.remove(w.video) }; waiting = [] }
        /// How many minutes until it goes on, if that was enough for now.
        mutating func wait(_ now: Double) -> Int? { open(true, now) || Net.gone ? nil : Int((now < notBefore ? notBefore - now : IN - (now - (asked.first?.at ?? now))) / 60) + 1 }
    }
    private static let line = Guarded(Line())
    private static var clock: Double { ProcessInfo.processInfo.systemUptime }

    /// This song is on screen, plays or is about to: its label is asked for, if it isn't known. `lookedFor`: it was searched for or opened, and isn't only yours.
    static func look(_ t: Track, _ lookedFor: Bool) {
        guard on, t.localPath == nil, let v = video(t) else { return } // (from another service: known once it was matched)
        let starts = line.with { l -> Bool in
            // (What the artist's other songs answer isn't asked for, but it may be later: it isn't "seen".)
            if l.seen.contains(v) || !l.open(lookedFor, clock) || !known.with({ $0.asks(v, t, Store.today) }) { return false }
            l.seen.insert(v)
            l.waiting.insert(Wait(video: v, song: t, lookedFor: lookedFor), at: 0)
            if l.waiting.count > 120 { l.seen.remove(l.waiting.removeLast().video) }
            if l.atIt >= 3 { return false }
            l.atIt += 1
            return true
        }
        if starts { Task.detached(priority: .utility) { await work() } }
    }

    /// How many songs YouTube was asked about, how many of them have its label, and in how many minutes it goes on.
    static func soFar() -> (asked: Int, made: Int, wait: Int?) { let w = line.with { $0.wait(clock) }; return known.with { ($0.made.count + $0.not.count, $0.made.count, w) } }

    private static func work() async {
        await freshList()
        while let w = line.with({ l -> Wait? in let w = known.with { l.next($0, clock, Store.today) }; if w == nil { l.atIt -= 1 }; return w }) {
            var ai: Bool?, trouble: Trouble?
            do { ai = try await ask(w.video) } catch { trouble = error as? Trouble ?? other("\(error)") }
            let new = ai.map { yes in known.with { $0.learn(w.song, w.video, yes, Store.today) } } ?? false
            line.with { l in
                l.flying.remove(byName(w.song))
                // Without the internet, or turned away: for another time.
                switch trouble {
                case .status(let no)? where no == 403 || no == 429:
                    l.notBefore = clock + 3600
                    Store.log("ai: YouTube won't say more for now: HTTP \(no)")
                    fallthrough
                case .down?, .stopped?: l.seen.remove(w.video); l.giveUp()
                default: break
                }
            }
            if new { found() }
            try? await Task.sleep(for: .milliseconds(150))
        }
        save()
    }

    /// Whether YouTube labels a video as made with AI.
    private static func ask(_ video: String) async throws -> Bool {
        let client = obj(["clientName": "ANDROID_MUSIC", "clientVersion": CLIENT, "androidSdkVersion": 36, "osName": "Android", "osVersion": "16", "hl": "en", "gl": "US"])
        let body = obj(["videoId": video, "isAudioOnly": true, "context": obj(["client": client])])
        guard let r = read(try await Net.post("https://music.youtube.com/youtubei/v1/next?prettyPrint=false", body, [("User-Agent", AGENT), ("X-Goog-FieldMask", ONLY)]), video) else { throw other("no word about this song") }
        return r
    }

    /// What the answer says, if it's one about this video.
    static func read(_ v: Json, _ video: String) -> Bool? {
        if v.at("/currentVideoEndpoint/watchEndpoint/videoId").str != video { return nil }
        return v.at("/playerOverlays/playerOverlayRenderer/subtitleBadges").list.contains {
            let b = $0["musicInlineBadgeRenderer"]
            return b.at("/onTap/elementsCommand/showActionSheetCommand/sheetId").str == "ai_label" || b.at("/label/runs/0/text").str == "AI"
        }
    }

    /// Once a week the list is fetched again, if it's wanted.
    private static func freshList() async {
        guard known.with({ $0.wanted && Store.today - $0.listed >= 7 }), let new = try? await names(Net.json(LIST)) else { return }
        known.with {
            $0.listed = Store.today
            if !new.isEmpty, new.count < 100_000, new.allSatisfy({ $0.count == 24 && $0.hasPrefix("UC") }) { $0.relist(new) }
        }
        found()
    }
}
