// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// Finds a song on YouTube and streams its audio.
///
/// YouTube gives everyone who asks a "visitor" id, and refuses the audio of about half of them: the addresses look normal, but answer 403. So
/// a visitor is tried on the end of the one file that's needed, swapped when it's refused, and kept while it works. YouTube's iPhone app gets
/// the same file's address much quicker, but that one only serves the first minute: both are asked at once, the song starts on the quick one,
/// and the rest comes from the other.
enum Yt {
    private static let player = "https://www.youtube.com/youtubei/v1/player?prettyPrint=false"
    private static let visitorAgent = "com.google.android.youtube/20.10.38 (Linux; U; ANDROID 11) gzip"
    private static let lookupAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
    private static let quickAgent = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"
    private static let maxVisitors = 5
    /// How long YouTube isn't asked after it refused, in seconds: longer every time.
    private static let RESTS = [30.0, 90, 240, 600, 1200]
    /// This many songs of a list are checked right away. It's the searches YouTube counts: about 130 in 40 minutes were too many (measured on 1 January 2027), and then there are
    /// none for anybody in that network, while pages and songs still come.
    static let SEARCHES = 30
    /// Songs of a list that's checked are searched for, and songs that are downloaded are looked up: not all at once.
    private static let searches = Guarded(Pace(many: SEARCHES, apart: 90)), lookups = Guarded(Pace(many: 200, apart: 15))
    /// Waits until the next song of a list may be searched for. False: YouTube refuses, so it's for another time.
    static func maySearch() async -> Bool {
        while true {
            guard let w = Questions.crowded || !Questions.room ? 60 : searches.with({ $0.wait(Pace.now) }) else { return false }
            if w <= 0 { return true }
            try? await Task.sleep(for: .seconds(w))
        }
    }
    /// Whether a search nobody waits for (a photo, say) may go out now, which counts as one. If not, it's for another time.
    static func mayLookAside() -> Bool {
        if !Questions.room || searches.with({ $0.wait(Pace.now) }) != 0 { return false }
        searches.with { $0.asked(refused: false, Pace.now) }
        return true
    }
    /// How long a download waits before it asks for its song, in seconds.
    static func pace(_ t: Track) -> Double { known(t).map { Cache.has($0) } == true ? 0 : lookups.with { $0.wait(Pace.now) } ?? 0 }

    struct Stream: Sendable {
        let url: String, itag: Int, mp4: Bool
        let bitrate: Int64, length: Int64
        let seconds: Double
        var ext: String { mp4 ? "m4a" : "webm" }
    }

    private(set) static var incoming = URL(fileURLWithPath: NSTemporaryDirectory())
    private static let streams = Once<String, [Stream]>(4 * 3600)
    private static let quick = Once<String, [Stream]>(3600)
    private static let songs = Once<String, SongFile>(24 * 3600)
    private static let matching = Once<String, String>(1)
    private static let matches = Guarded<[String: String]>(kept("matches-v4.json"))
    /// Uploads picked by hand, by song key.
    private static let picked = Guarded<[String: String]>(kept("picked.json"))
    private static let loudness = Guarded<[String: Double]>(Dictionary(Store.load("loudness.json").map.compactMap { k, v in v.num.map { (k, $0) } }, uniquingKeysWith: { $1 }))
    private static let visitors = Visitors()
    private static var speed = 0.0
    private static let playing = Guarded<Set<String>>([])
    private static let warming = Guarded<Int>(0)

    static var quality = Quality.high { didSet { if oldValue != quality { songs.clear() } } }

    private static func kept(_ name: String) -> [String: String] { Dictionary(Store.load(name).map.compactMap { k, v in v.str.map { (k, $0) } }, uniquingKeysWith: { $1 }) }

    static func open(_ cache: URL) {
        incoming = cache.appendingPathComponent("incoming")
        try? FileManager.default.removeItem(at: incoming)
        try? FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
    }

    /// Has a visitor and open lines ready before the first song is asked for: that's most of what a cold start waits for.
    static func wake() {
        if Net.gone { return }
        Task.detached { _ = try? await visitors.get() }
        for u in ["https://www.youtube.com/generate_204", "https://music.youtube.com/generate_204", "https://redirector.googlevideo.com/generate_204"] { Net.greet(u) }
    }

    /// (A lossless file of your own is left as it is.)
    static func loudness(of t: Track) -> Double? { Local.lossless(t) != nil ? nil : known(t).flatMap { id in loudness.with { $0[id] } } }

    /// YouTube measures every song: kept, for playing them all at the same loudness.
    private static func learnLoudness(_ id: String, _ v: Json) {
        let c = v.at("/playerConfig/audioConfig")
        guard let l = c["trackAbsoluteLoudnessLkfs"].num ?? c["loudnessDb"].num.map({ $0 - 14 }) else { return }
        if loudness.with({ $0.updateValue(l, forKey: id) }) == nil { Store.save("loudness.json") { loudness.value.json } }
    }

    // MARK: - visitors

    private actor Visitors {
        private var id: String?
        private var asking: Task<String, Error>?
        /// Songs looked up together share one.
        func get() async throws -> String {
            if let id { return id }
            if let asking { return try await asking.value }
            let ask = Task { () throws -> String in
                let text = try await Net.text("https://www.youtube.com/sw.js_data", [("User-Agent", visitorAgent), ("Accept", "application/json")])
                guard let id = try? Json.parse(text.without(prefix: ")]}'")).at("/0/2/0/0/13").str, !id.isEmpty else { throw other("YouTube's visitor data looks different") }
                return id
            }
            asking = ask
            defer { asking = nil }
            let new = try await ask.value
            id = new
            return new
        }
        func drop(_ refused: String) { if id == refused { id = nil } }
    }

    private static func read(_ v: Json) -> [Stream] {
        v.at("/streamingData/adaptiveFormats").list.compactMap { f in
            // Not the loudness-normalized twins, nor dubbed versions.
            guard let mime = f["mimeType"].str, mime.hasPrefix("audio/"), f["isDrc"].bool != true, f.at("/audioTrack/audioIsDefault").bool != false,
                  let url = f["url"].str, let itag = f["itag"].int, let length = f["contentLength"].str.flatMap({ Int64($0) }), length > 0 else { return nil }
            return Stream(url: url, itag: itag, mp4: mime.hasPrefix("audio/mp4"), bitrate: f["bitrate"].long ?? 0, length: length, seconds: (f["approxDurationMs"].str.flatMap { Double($0) } ?? 0) / 1000)
        }
    }

    /// The file for the chosen quality.
    private static func pick(_ all: [Stream]) -> Stream? {
        let opus = all.filter { !$0.mp4 && (249...251).contains($0.itag) }
        let wanted = quality == .high ? opus.max { $0.bitrate < $1.bitrate } : quality == .saver ? opus.min { $0.bitrate < $1.bitrate } : nil
        return wanted ?? all.first { $0.itag == 140 } ?? all.filter(\.mp4).max { $0.bitrate < $1.bitrate }
    }

    /// Everyone was turned away: for a while YouTube isn't asked again, that would only make it worse. (`times` in a row; `asked`: when it was asked last.)
    private static let rest = Guarded((until: Date.distantPast, times: 0, asked: Date.distantPast))
    private static var resting: Bool { Date() < rest.value.until }
    /// Whether songs are turned away too, not only searches.
    static var turnedAway: Bool { resting }
    private static func refused() -> Trouble {
        let long = rest.with { r -> Double? in
            if Date() < r.until { return nil }
            let s = RESTS[min(r.times, RESTS.count - 1)]
            r.times += 1
            r.until = Date().addingTimeInterval(s)
            return s
        }
        if let long { Store.log("youtube: not asked for songs for \(Int(long)) s") }
        return .refused
    }
    /// Somebody tapped a song: that's worth a question, though not with every tap.
    static func knock() { Questions.knock(Searches.TAP); rest.with { if Date() < $0.until, Date().timeIntervalSince($0.asked) > 12 { $0.until = .distantPast } } }

    /// A video's audio files, at addresses that were just tried.
    private static func lookUp(_ id: String) async throws -> [Stream] {
        if resting { throw Trouble.refused }
        rest.with { $0.asked = Date() }
        lookups.with { $0.asked(refused: false, Pace.now) }
        var odd: String?
        var signs = 0
        var why: [String] = []
        for n in 1...maxVisitors {
            let visitor = try await visitors.get()
            let answer: Json
            do {
                answer = try await Net.post(player, obj(["videoId": id, "contentCheckOk": true, "racyCheckOk": true, "context": obj(["client": obj([
                    "clientName": "VISIONOS", "clientVersion": "1.02", "deviceMake": "Apple", "deviceModel": "RealityDevice17,1", "osName": "visionOS", "osVersion": "26.5.23O471",
                    "visitorData": visitor, "hl": "en", "gl": "US", "utcOffsetMinutes": 0])])]), [("User-Agent", lookupAgent)])
            } catch Trouble.status(let code) where code == 403 || code == 429 {
                why.append("asked: \(code)")
                await visitors.drop(visitor)
                continue
            }
            let status = answer.at("/playabilityStatus/status").str ?? "EMPTY"
            let reason = answer.at("/playabilityStatus/reason").str ?? ""
            if status == "OK" {
                learnLoudness(id, answer)
                let audio = read(answer)
                guard let wanted = pick(audio) else { throw other("no audio for this video") }
                guard let no = await refusal(wanted) else {
                    if n > 1 { Store.log("youtube: \(id): visitor \(n) was accepted (\(why))") }
                    rest.with { $0.times = 0 }
                    return audio
                }
                why.append(no)
            } else if status == "LOGIN_REQUIRED", reason.lowercased().contains("age") {
                throw other("YouTube only plays this for people who are signed in")
            } else if status == "LOGIN_REQUIRED" {
                // It's about this connection, not about who asks: another visitor or two won't change it, and many of them only make it last.
                signs += 1
                if signs >= 2 { Store.log("youtube: \(id): wants a sign-in from this connection"); throw refused() }
            } else {
                // The same from a second visitor: it's the video.
                if odd == status { throw other(reason.some ?? status) }
                odd = status
            }
            if status != "OK" { why.append("\(status) \(reason.prefix(40))") }
            await visitors.drop(visitor)
        }
        Store.log("youtube: \(id): \(maxVisitors) visitors in a row were refused (\(Set(why)))")
        throw refused()
    }

    /// Whether an address really serves its file: nil, or why it doesn't. Its end is asked for: refused ones do give the start.
    private static func refusal(_ s: Stream) async -> String? {
        do {
            let (_, a) = try await Net.answer(Net.request(s.url, [("User-Agent", lookupAgent), ("Range", "bytes=\(s.length - 2)-\(s.length - 1)")]))
            return a.statusCode == 206 ? nil : "\(a.statusCode)"
        } catch { return "\(said(error).prefix(60))" }
    }

    /// Asked as a visitor too: without one, YouTube wants a sign-in from addresses it has seen a lot of. A visitor it still doesn't like is swapped once.
    private static func quickAnswer(_ id: String) async throws -> Json {
        var answer = Json.none
        if resting { return answer }
        for n in 1...2 {
            let visitor = try await visitors.get()
            answer = try await Net.post(player, obj(["videoId": id, "contentCheckOk": true, "racyCheckOk": true, "context": obj(["client": obj([
                "clientName": "IOS", "clientVersion": "20.10.4", "deviceMake": "Apple", "deviceModel": "iPhone16,2", "osName": "iPhone", "osVersion": "18.3.2.22D82", "visitorData": visitor, "hl": "en", "gl": "US"])])]),
                [("User-Agent", quickAgent)])
            let status = answer.at("/playabilityStatus/status").str
            if status != "LOGIN_REQUIRED" || (answer.at("/playabilityStatus/reason").str ?? "").lowercased().contains("age") { break }
            Store.log("youtube: \(id): the quick way: visitor \(n): \(status ?? "")")
            await visitors.drop(visitor)
        }
        return answer
    }

    private static func quickStreams(_ id: String) async throws -> [Stream] {
        try await quick.get(id) {
            let v = try await quickAnswer(id)
            guard v.at("/playabilityStatus/status").str == "OK" else { return [] }
            learnLoudness(id, v)
            return read(v)
        }
    }
    private static func allStreams(_ id: String) async throws -> [Stream] {
        try await streams.get(id) {
            do { return try await lookUp(id) } catch Trouble.down { try? await Task.sleep(nanoseconds: 700_000_000); return try await lookUp(id) }
        }
    }

    // MARK: - fetching a song

    /// Downloads into the song, from where it stands up to `end`, a few MB at a time (YouTube slows down single requests for whole files).
    private static func fetch(_ url: String, _ song: SongFile, _ end: Int64, _ agent: String) async throws {
        while song.available < end {
            let from = song.available
            let to = min(end, from + 4 << 20) - 1
            let since = Date()
            try await Pour.shared.run(Net.request(url, [("User-Agent", agent), ("Range", "bytes=\(from)-\(to)")]), accept: { $0 == 206 || from == 0 && $0 == 200 }) { d in
                song.append(d)
                song.speed = Double(song.available - from) / max(Date().timeIntervalSince(since), 0.02)
                speed = song.speed
                return song.available <= to && song.failed == nil && !unwanted(song)
            }
            if unwanted(song) { throw skipped }
            if let e = song.failed { throw e }
            if song.available == from { throw Trouble.down("no data") }
        }
    }

    /// Starts a song's download; returns as soon as its file is known, before anything of it is in.
    private static func start(_ id: String) async throws -> SongFile {
        Task.detached { _ = try? await allStreams(id) }
        let q = (try? await quickStreams(id)).flatMap(pick)
        var found = q
        if found == nil { found = pick(try await allStreams(id)) }
        guard let s = found else { throw other("no audio for this video") }
        let song = SongFile(id, s.length, s.ext, s.seconds)
        song.speed = speed
        Task.detached {
            if let q {
                // The quick address refuses anything past the song's first minute.
                let serves = q.seconds > 0 ? Int64(Double(q.length) * 45 / q.seconds) : 256 * 1024
                do { try await fetch(q.url, song, min(serves, 1 << 20, q.length), quickAgent) } catch where !unwanted(song) {
                    Store.log("songs: \(id): the quick part stopped: \(said(error))")
                    quick.forget(id)
                } catch {}
            }
            await finish(song)
        }
        return song
    }

    /// Skipped: the rest would only use up data.
    private static let skipped = other("skipped")
    /// Neither playing nor next, and nobody downloads it. (It was asked for before that was last told: it may only be told about in a moment.)
    private static func unwanted(_ s: SongFile) -> Bool { told.value > s.since && !playing.with { $0.contains(s.id) } && held.with { $0[s.id] == nil } }
    private static let told = Guarded(Date.distantPast)
    /// Being copied somewhere, by so many.
    private static let held = Guarded<[String: Int]>([:])
    /// Nobody lets go of the song while this is done with it.
    static func holding(_ t: Track, _ work: () async throws -> Void) async throws {
        let id = try await videoId(t)
        held.with { $0[id, default: 0] += 1 }
        defer { held.with { let n = ($0[id] ?? 1) - 1; $0[id] = n > 0 ? n : nil }; release() }
        try await work()
    }

    private static func finish(_ song: SongFile) async {
        let since = Date()
        var tries = 0
        while !song.complete {
            if unwanted(song) { songs.forget(song.id); song.fail(skipped); return song.drop() }
            guard let why = await goOn(song) else { break }
            if unwanted(song) { continue }
            Store.log("songs: \(song.id): stopped at \(song.available / 1024) of \(song.length / 1024) KB: \(why)")
            streams.forget(song.id)
            if case .noRoom = why { songs.forget(song.id); return song.fail(why) }
            let waits = why.isDown && Date().timeIntervalSince(since) < (Net.gone ? 10 : 300)
            if !waits { tries += 1 }
            var final = tries >= 3
            if case .refused = why { final = true }
            if final {
                songs.forget(song.id)
                return song.fail(why)
            }
            try? await Task.sleep(nanoseconds: waits ? 2_000_000_000 : 700_000_000)
        }
        Cache.keep(song)
        release()
    }

    /// Fetches the rest of it. Says why it stopped, if it did.
    private static func goOn(_ song: SongFile) async -> Trouble? {
        do {
            // The very same file at the usual address has the same size.
            guard let same = try await allStreams(song.id).first(where: { $0.length == song.length && $0.ext == song.ext }) else { return other("YouTube doesn't offer the rest of this file") }
            try await fetch(same.url, song, song.length, lookupAgent)
            return nil
        } catch { return error as? Trouble ?? .other(said(error)) }
    }

    /// Lets go of finished songs that are neither playing nor next.
    private static func release() {
        let here = playing.value
        songs.keep { id, s in
            guard !here.contains(id), held.with({ $0[id] == nil }), let s, s.complete else { return true }
            s.drop()
            return false
        }
    }

    /// The playing song and the next one: what isn't let go of.
    static func nowPlaying(_ ids: [String]) { playing.value = Set(ids); told.value = Date(); release() }

    static func videoId(_ t: Track) async throws -> String {
        if let id = known(t) { return id }
        return try await matching.get(t.key) {
            let id = try await findVideo(t)
            remember(t.key, id)
            return id
        }
    }
    private static func remember(_ key: String, _ id: String) { matches.with { $0[key] = id }; Store.save("matches-v4.json") { matches.value.json } }

    /// The video a song plays, if that's known already.
    static func known(_ t: Track) -> String? {
        if let p = picked.with({ $0[t.key] }) { return p }
        guard t.spotifyId == nil, let id = t.youtubeId else { return matches.with { $0[t.key] } }
        // (A song that was kept as its music video. One that was brought in as a video stays one.)
        return t.album == "YouTube" ? id : matches.with { $0["video:\(id)"] } ?? id
    }
    /// Which song each of these music videos is, so that songs kept from an album play what's on the album.
    static func unfilm(_ videos: [String: String]) {
        let news = matches.with { m -> Bool in let new = videos.filter { m["video:\($0.key)"] != $0.value }; for (v, s) in new { m["video:\(v)"] = s }; return !new.isEmpty }
        if news { Store.save("matches-v4.json") { matches.value.json } }
    }
    static func isPicked(_ t: Track) -> Bool { picked.with { $0[t.key] != nil } }

    /// What's known about songs here, for another device: which video each is, which one was picked by hand, and how loud they are.
    static var all: (matches: [String: String], picked: [String: String], loudness: [String: Double]) { (matches.value, picked.value, loudness.value) }
    /// What another device of the same person knows already. What's known here stays.
    static func learn(_ m: Json, _ p: Json, _ l: Json) {
        func videos(_ j: Json) -> [(String, String)] { j.map.compactMap { k, v in v.str.flatMap { id in (1...20).contains(id.utf8.count) && id.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 } ? (k, id) : nil } } }
        matches.with { for (k, v) in videos(m) where $0[k] == nil { $0[k] = v } }
        picked.with { for (k, v) in videos(p) where $0[k] == nil { $0[k] = v } }
        loudness.with { for (k, v) in l.map where $0[k] == nil { if let n = v.num, n.isFinite { $0[k] = n } } }
        Store.save("matches-v4.json") { matches.value.json }
        Store.save("picked.json") { picked.value.json }
        Store.save("loudness.json") { loudness.value.json }
    }

    /// One that was picked on another device, or isn't any more.
    static func take(pick key: String, _ video: String?) {
        let good = video.flatMap { v in (1...20).contains(v.utf8.count) && v.utf8.allSatisfy { ($0 | 32 >= 97 && $0 | 32 <= 122) || (48...57).contains($0) || $0 == 45 || $0 == 95 } ? v : nil }
        picked.with { $0[key] = good }
        Store.save("picked.json") { picked.value.json }
    }

    /// Another upload for a song, picked by hand.
    static func choose(_ key: String, _ video: String) { picked.with { $0[key] = video }; Store.save("picked.json") { picked.value.json } }

    /// What to play for a song: its own file, or the song on its way in.
    static func audio(_ t: Track) async throws -> Source {
        if let p = t.localPath {
            let u = Local.file(p)
            guard FileManager.default.fileExists(atPath: u.path) else { throw other("The file isn't there any more") }
            return .whole(u)
        }
        if t.title.trimmed.isEmpty { throw other("this song isn't available on Spotify any more") }
        // Your own lossless file of it goes before everything else.
        if let p = Local.better(t) { return .whole(Local.file(p)) }
        if let f = Offline.find(t.key) { return .whole(f) }
        let id = try await videoId(t)
        if let f = Cache.find(id) { return .whole(f) }
        let song = try await songs.get(id) { try await start(id) }
        if song.failed != nil { songs.forget(id); return .coming(try await songs.get(id) { try await start(id) }) }
        return .coming(song)
    }

    /// Gets a song ready to start fast. `whole`: its download starts too (the next one in the queue, one that's being touched).
    static func warm(_ t: Track, whole: Bool = false) {
        if t.localPath != nil || t.title.isEmpty || Net.gone || Offline.has(t.key) || !whole && (warming.value >= 3 || Questions.crowded) || Local.better(t) != nil { return }
        warming.with { $0 += 1 }
        Task.detached {
            defer { warming.with { $0 -= 1 } }
            guard let id = try? await videoId(t), !Cache.has(id) else { return }
            if whole { _ = try? await audio(t) } else { async let a = try? quickStreams(id); async let b = try? allStreams(id); _ = await (a, b) }
        }
    }

    // MARK: - which upload is the song

    private static func findVideo(_ t: Track) async throws -> String {
        let title = cleanTitle(t.title)
        // A result without the song's title is another song, and one by none of its artists is a different song with the same name: playing
        // nothing beats playing those.
        let all: [(Candidate, Double)]
        do { all = try await candidates(t, title) } catch let e as Trouble { if case .status = e, e.limited { throw Trouble.noSearch }; throw e }
        guard let best = all.filter({ $0.0.isSong(t, title) }).max(by: { $0.1 < $1.1 }) else { throw other("couldn't find \"\(t.artist) - \(title)\" on YouTube") }
        return best.0.id
    }

    /// Everything a search finds for a song, the likeliest first.
    static func choices(_ t: Track) async throws -> [Candidate] { try await candidates(t, cleanTitle(t.title)).sorted { $0.1 > $1.1 }.map(\.0) }

    struct Review: Sendable { var id: String?; var doubt: String?; var others: [Candidate] = [] }
    /// Looks a song up and says what's doubtful about what was found: the one that plays, why, and what else there is.
    static func review(_ s: Track) async throws -> Review {
        if isPicked(s) { return Review() } // settled already
        let title = cleanTitle(s.title)
        let all = try await candidates(s, title).sorted { $0.1 > $1.1 }.map(\.0)
        let known = matches.with { $0[s.key] }
        let best = known ?? all.first { $0.isSong(s, title) }?.id
        if let best, known == nil { remember(s.key, best) }
        let doubt = best == nil ? t("Not found. These come closest") : all.first { $0.id == best }?.doubt(s)
        return Review(id: best, doubt: doubt, others: all.sorted { a, b in (a.id == best ? 0 : 1, a.titleFits(title) ? 0 : 1) < (b.id == best ? 0 : 1, b.titleFits(title) ? 0 : 1) })
    }

    private static func candidates(_ t: Track, _ title: String) async throws -> [(Candidate, Double)] {
        // With each credited artist, then all together: the first can be something a search can't use ("¥$").
        let artists = t.artist.split(separator: ",").map { String($0).trimmed }.filter { !$0.isEmpty }
        var queries = artists.map { "\($0) \(title)" }
        if artists.count > 1 { queries.append("\(artists.joined(separator: " ")) \(title)") }
        if queries.isEmpty { queries.append(title) }
        var out: [(Candidate, Double)] = []
        var trouble: Error?
        func add(_ found: [Candidate]) { for (i, c) in found.enumerated() where !out.contains(where: { $0.0.id == c.id }) { out.append((c, c.score(i, t, title))) } }
        for q in queries {
            var no = false
            do { add(try await Ytm.searchSongs(q).prefix(10).map { Candidate($0) }) } catch { trouble = error; if case .status(let c)? = error as? Trouble { no = c == 403 || c == 429 } }
            searches.with { $0.asked(refused: no, Pace.now) }
            if no { break } // (the same in other words would be refused just as well)
            if out.contains(where: { $0.0.isSong(t, title) }) { return out }
        }
        // Unreleased songs often aren't on YouTube Music; YouTube itself may have an upload.
        do { add(try await searchVideos("\(t.primaryArtist) - \(title)")) } catch { trouble = error }
        if out.isEmpty, let trouble { throw trouble }
        return out
    }

    /// YouTube's own search (not YouTube Music's).
    static func searchVideos(_ query: String) async throws -> [Candidate] {
        let v = try await Ytm.web("www.youtube.com", "search", "WEB", obj(["query": query, "params": "EgIQAQ=="]))
        return Array(v.findAll("videoRenderer").compactMap { r -> Candidate? in
            guard let id = r["videoId"].str else { return nil }
            return Candidate(id, Ytm.text(r["title"]), Ytm.text(r["ownerText"]), Ytm.duration(Ytm.text(r["lengthText"])) ?? 0, nil, false, "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")
        }.prefix(10))
    }

    /// One video, as a song.
    static func video(_ id: String) async throws -> Track {
        let d = try await quickAnswer(id)["videoDetails"]
        guard let title = d["title"].str else { throw other("YouTube doesn't have that video") }
        let artist = (d["author"].str ?? "").without(suffix: " - Topic")
        return Track(title: title.without(prefix: "\(artist) - "), artist: artist, album: "YouTube", duration: d["lengthSeconds"].str.flatMap { Double($0) } ?? 0, image: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg", youtubeId: id)
    }
}
