// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// Everything Yield knows about somebody, as one piece of JSON to take along to another device: the same as the desktop's (`carry.rs`) and Android's.
/// Songs themselves aren't in it, only which ones they are; nor what belongs to a device.
enum Pack {
    static let FORMAT = "yield-data"
    /// Pictures of playlists that are files here go along if they aren't larger than this, and as many as fit in that.
    static let PICTURE = 3 << 20, PICTURES = 24 << 20

    /// What there can be in a package, as it's called there and on the screen.
    static let KINDS = [("liked", "Liked songs"), ("playlists", "Playlists"), ("saved", "Saved albums and playlists"), ("following", "Artists you follow"), ("history", "Plays in your history"), ("settings", "Settings and look")]

    /// The settings that go along. (What isn't here belongs to the phone, or only remembers something.) Lists of one's own grow, the others are replaced.
    static let TAKEN = ["Look", "PlayLook", "PhoneButtons", "LookColorMode", "LookColor", "LightMode", "Language", "BackdropTint", "BackdropBrightness", "BackdropMode", "BackdropColor1", "BackdropColor2", "BackdropMotion", "HomeVisual", "PlayingMark", "ThemeId",
        "AudioQuality", "SameLoudness", "LoudnessLevel", "PauseOnUnplug", "Lossless", "Speed", "Semitones", "PitchFollows", "Reverb", "Room", "Orbit", "OrbitSeconds", "EqEnabled", "EqGains",
        "CinemaLyrics", "TranslateLyrics", "TranslateTo", "LyricsFirst", "CinemaBarHides", "PhoneBarSeconds", "PhoneCover", "LibraryList", "PhoneLibraryOrder", "LibrarySections", "LibrarySectionOrder", "Taste", "HotList",
        "MixDots", "MixDynamic", "MixNames", "ListDots", "ListDynamic", "ListNames", "GenreDots", "GenreIcons", "GenreNames", "GenreDynamic", "ServiceCorner", "DoubleClick", "DownloadLyrics", "ImportCheck", "NewMusic", "NewMusicFrom", "ShowStats"]
    static let GROWING = ["OwnThemes", "EqOwn", "RecentSearches"]
    private static let RANGES: [String: ClosedRange<Double>] = ["BackdropTint": 0...100, "BackdropBrightness": 0...100, "Speed": 0.5...2, "Semitones": -12...12, "Reverb": 0...100, "OrbitSeconds": 3...30, "PhoneBarSeconds": 1...15, "PhoneCover": 50...100]

    /// Of these settings only the ones that go along.
    static func settings(_ all: Json) -> Json { let f = all.map.filter { TAKEN.contains($0.key) || GROWING.contains($0.key) }; return .object(.init(f.map(\.key), f.map(\.value))) }

    // MARK: - what's in one

    struct Count: Hashable, Sendable, Identifiable { let name: String, n: Int; var id: String { name } }
    /// How much of what there is. (`j` is what the other one says about it.)
    static func counts(_ j: Json) -> [Count] { KINDS.compactMap { k, name in j[k].int.flatMap { $0 > 0 ? Count(name: name, n: $0) : nil } } }
    /// The same for a whole package.
    static func about(_ j: Json) -> Json {
        func many(_ v: Json) -> Int { v.list.count }
        let l = j["library"]
        return obj(["liked": many(l["liked"]), "playlists": many(l["playlists"]), "saved": many(l["saved"]), "following": many(l["following"]), "history": many(j["listening"]["history"]), "settings": j["settings"].map.isEmpty ? 0 : 1])
    }

    /// A file that was opened: whose it is, when it was made, and what's in it.
    struct Opened: Sendable { let who: Nearby.Who, made: String, what: [Count], pack: Json }
    static func open(_ j: Json) -> Opened? {
        guard j["format"].str == FORMAT else { return nil }
        let from = j["from"]
        return Opened(who: Nearby.Who(name: from["name"].str.map(Nearby.plain) ?? "", system: from["system"].str ?? ""), made: String((j["made"].str ?? "").prefix(10)), what: counts(about(j)), pack: j)
    }

    // MARK: - taking it over

    /// A picture's address, if it's one that works everywhere.
    static func picture(_ url: String?) -> String? { url.flatMap { $0.hasPrefix("https://") || $0.hasPrefix("http://") || Covers.isDrawn($0) ? $0 : nil } }

    /// Songs as they came. One that was a file over there is looked for like any other, unless that file is here too.
    static func songs(_ j: Json) -> [Track] {
        Track.list(j).filter { !$0.title.isBlank || $0.spotifyId != nil }.map { s in
            let here = s.localPath.flatMap { p in p.hasPrefix("own/") && !p.contains("..") && FileManager.default.fileExists(atPath: Local.file(p).path) ? p : nil }
            return Track(title: s.title, artist: s.artist, album: s.album, duration: s.duration, spotifyId: s.spotifyId, explicit: s.explicit, image: picture(s.image), youtubeId: s.youtubeId, localPath: here, artistId: s.artistId, albumId: s.albumId, artists: s.artists)
        }
    }
    /// The songs that aren't there yet come after the ones that are.
    static func added(_ mine: [Track], _ theirs: [Track]) -> [Track] { var have = Set(mine.map(\.key)); return mine + theirs.filter { have.insert($0.key).inserted } }

    /// These settings with the ones that came along on. What this phone doesn't know, or what makes no sense, stays out.
    static func taken(_ s: Settings, _ came: Json) -> Settings {
        var all = s.json
        let themes = Set(ColorTheme.all.map(\.id) + came["OwnThemes"].list.compactMap { $0["Id"].str } + s.ownThemes.map(\.id))
        for k in TAKEN {
            let new = came[k], now = all[k]
            var to = new
            switch (new, now) {
            case (.whole, .whole), (.whole, .number), (.number, .whole), (.number, .number), (.whole, .none), (.number, .none): if let r = RANGES[k], let n = new.num { to = .number(n.clamped(r.lowerBound, r.upperBound)) }
            case (.text(let t), .text), (.text(let t), .none): if k == "ThemeId", t != "dynamic", !themes.contains(t) { continue }
            case (.bool, .bool), (.array, .array): break
            case (.object, .object): to = now.with(new)
            default: continue
            }
            all = all.with(.object(.init([k], [to])))
        }
        var n = Settings(all)
        func grown<T, K: Hashable>(_ mine: [T], _ theirs: [T], _ key: (T) -> K) -> [T] { var have = Set(mine.map(key)); return mine + theirs.filter { have.insert(key($0)).inserted } }
        func things(_ k: String) -> [Json] { came[k].list.filter { if case .object = $0 { return true }; return false } }
        n.ownThemes = grown(s.ownThemes, things("OwnThemes").map(ColorTheme.read).filter { !$0.id.isEmpty }) { $0.id }
        n.eqOwn = grown(s.eqOwn, things("EqOwn").map(EqCurve.read)) { $0.name }
        n.recentSearches = Array(grown(s.recentSearches, came["RecentSearches"].strings) { $0 }.prefix(12))
        return n
    }

    /// A picture that came along becomes a file, called after what's in it.
    static func keep(picture text: String?) -> String? {
        guard let b = text.flatMap(Seal.bytes), (4...PICTURE).contains(b.count) else { return nil }
        func begins(_ x: UInt8...) -> Bool { b.starts(with: x) }
        guard let end = begins(0x89, 0x50, 0x4E, 0x47) ? "png" : begins(0xFF, 0xD8) ? "jpg" : begins(0x52, 0x49, 0x46, 0x46) ? "webp" : nil else { return nil }
        let file = "pictures/\(Seal.sha256(b).prefix(8).map { String(format: "%02x", $0) }.joined()).\(end)", to = Store.data.appendingPathComponent(file)
        try? FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: to.path) { guard (try? b.write(to: to, options: .atomic)) != nil else { return nil } }
        return "data/\(file)"
    }

    /// What a package brings, read and made safe.
    struct Brought: Sendable {
        let liked: [Track], playlists: [Playlist], saved: [Kept], tracks: [String: [Track]], following: [Followed], heard: [Listen], mix: String?, all: Json
        init(_ j: Json) {
            let l = j["library"], pictures = j["pictures"]
            func file(_ p: String?) -> String? { p.flatMap { Covers.isDrawn($0) ? $0 : Pack.keep(picture: pictures[$0].str) } }
            liked = Pack.songs(l["liked"])
            playlists = l["playlists"].list.map { p in var n = Playlist(p); n.tracks = Pack.songs(p["Tracks"]); n.coverPath = file(n.coverPath); n.coverUrl = Pack.picture(n.coverUrl); return n }.filter { !$0.id.isEmpty }
            saved = l["saved"].list.map { var n = Kept($0); n.image = Pack.picture(n.image); return n }.filter { !$0.id.isEmpty }
            tracks = Dictionary(l["tracks"].map.map { ($0.key, Pack.songs($0.value)) }, uniquingKeysWith: { $1 })
            following = l["following"].list.map { var n = Followed.read($0); n.image = Pack.picture(n.image); return n }.filter { !$0.id.isEmpty }
            heard = j["listening"]["history"].list.map { var n = Listen($0); n.image = Pack.picture(n.image); return n }.filter { !$0.at.isEmpty }
            mix = file(j["mix"].str)
            all = j
        }
    }
}
