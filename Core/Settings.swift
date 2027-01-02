// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

struct LyricsLook: Hashable, Sendable {
    var size = 100.0, gap = 100.0, blur = 100.0
    var json: Json { obj(["Size": size, "Gap": gap, "Blur": blur]) }
    static func read(_ j: Json) -> LyricsLook { LyricsLook(size: j["Size"].num ?? 100, gap: j["Gap"].num ?? 100, blur: j["Blur"].num ?? 100) }
}

/// A color theme: Yield's, or one of your own.
struct ColorTheme: Hashable, Sendable, Identifiable {
    var id = "", name = "", main = "", second = ""
    var isOwn = false
    var json: Json { obj(["Id": id, "Name": name, "Main": main, "Second": second, "IsOwn": isOwn]) }
    static func read(_ j: Json) -> ColorTheme { ColorTheme(id: j["Id"].str ?? "", name: j["Name"].str ?? "", main: j["Main"].str ?? "", second: j["Second"].str ?? "", isOwn: j["IsOwn"].bool ?? false) }

    static let all = [("mint", "Mint", "#DFF5CB", "#0A2410"), ("lemon", "Lemon", "#FFDE59", "#2B1C05"), ("peach", "Peach", "#FFB27A", "#2B1207"), ("coral", "Coral", "#FF7A6B", "#260A12"), ("rose", "Rose", "#FFA3C4", "#240A1E"),
        ("lavender", "Lavender", "#CDB8FF", "#0E0B22"), ("sky", "Sky", "#9CCBFF", "#07142B"), ("aqua", "Aqua", "#8FEBDD", "#04201B"), ("snow", "Snow", "#F2F2F0", "#141418")].map { ColorTheme(id: $0.0, name: $0.1, main: $0.2, second: $0.3) }
}

/// The desktop has ten bands: what they'd be at the phone's five.
func five(_ g: [Double]) -> [Double] {
    if g.count == 5 { return g }
    if g.count != 10 { return [0, 0, 0, 0, 0] }
    return BANDS.map { hz in
        let at = log2(hz / 31.25).clamped(0, 9), i = min(Int(at), 8) // (each of theirs is twice the one before)
        return (((g[i] + (g[i + 1] - g[i]) * (at - Double(i))) * 2).rounded() / 2).clamped(-12, 12)
    }
}

struct EqCurve: Hashable, Sendable {
    var name: String
    var gains: [Double]
    var json: Json { obj(["Name": name, "Gains": gains]) }
    static func read(_ j: Json) -> EqCurve { EqCurve(name: j["Name"].str ?? "", gains: five(j["Gains"].list.map { $0.num ?? 0 })) }
    static let all = [("Flat", [0.0, 0, 0, 0, 0]), ("Bass boost", [6, 4, 0, 0, 0]), ("Treble boost", [0, 0, 0, 3, 6]), ("Vocal", [-2, 0, 4, 3, 0]), ("Rock", [5, 2, -2, 2, 5]), ("Pop", [-1, 2, 4, 2, -1]), ("Electronic", [5, 3, 0, 2, 4]),
        ("Acoustic", [3, 1, 1, 2, 3]), ("Late night", [-3, 0, 2, 1, -3])].map { EqCurve(name: $0.0, gains: $0.1) }
}

/// Speed, pitch, effects and the equalizer: the ones for every song, or one song's own.
struct Sound: Hashable, Sendable {
    var speed = 1.0, semitones = 0.0, pitchFollows = false, reverb = 0.0, room = "hall", orbit = false, orbitSeconds = 10.0, eqEnabled = false
    var eqGains = [Double](repeating: 0, count: 5)

    /// Which of the usual edits this is, or "own".
    var style: String {
        let plain = semitones == 0 && !orbit
        if plain, speed == 1, reverb == 0 { return "normal" }
        if plain, pitchFollows, speed == 0.85, reverb == 0 { return "slowed" }
        if plain, pitchFollows, speed == 0.85, reverb == 35 { return "slowedreverb" }
        if plain, pitchFollows, speed == 1.25, reverb == 0 { return "nightcore" }
        return "own"
    }
    var changed: Bool { speed != 1 || pitchFollows || semitones != 0 || reverb != 0 || orbit }
    func styled(_ to: String) -> Sound {
        var s = self
        s.semitones = 0; s.orbit = false; s.reverb = to == "slowedreverb" ? 35 : 0
        s.speed = to == "nightcore" ? 1.25 : to.hasPrefix("slowed") ? 0.85 : 1
        s.pitchFollows = to != "normal"
        return s
    }
    static let STYLES = [("normal", "Normal"), ("slowed", "Slowed"), ("slowedreverb", "Slowed + reverb"), ("nightcore", "Nightcore")]
    static let ROOMS = [("room", "A room"), ("hall", "A hall"), ("space", "Huge")]
    var json: Json { obj(["Speed": speed, "Semitones": semitones, "PitchFollows": pitchFollows, "Reverb": reverb, "Room": room, "Orbit": orbit, "OrbitSeconds": orbitSeconds, "EqEnabled": eqEnabled, "EqGains": eqGains]) }
    static func read(_ j: Json) -> Sound {
        let d = Sound()
        return Sound(speed: j["Speed"].num ?? 1, semitones: j["Semitones"].num ?? 0, pitchFollows: j["PitchFollows"].bool ?? false, reverb: j["Reverb"].num ?? 0, room: j["Room"].str ?? d.room, orbit: j["Orbit"].bool ?? false,
            orbitSeconds: j["OrbitSeconds"].num ?? d.orbitSeconds, eqEnabled: j["EqEnabled"].bool ?? false, eqGains: five(j["EqGains"].list.map { $0.num ?? 0 }))
    }
}

/// Every setting. The names in the file are every Yield's, so settings can be carried over; what only another one knows stays as it is.
struct Settings: Hashable, Sendable {
    // the look
    var look = "glass", lookColorMode = "cover", lookColor = "#DFF5CB", lightMode = "dark", language = "windows"
    var backdropTint = 50.0, backdropBrightness = 50.0, homeVisual = "wave"
    /// What stands next to the playing song in lists.
    var playingMark = "wave"
    // the sound
    var audioQuality = "high", sound = Sound(), sameLoudness = false, loudnessLevel = "normal", pauseOnUnplug = true
    // lyrics
    var lyrics = LyricsLook(), translateLyrics = false, translateTo = "en", lyricsFirst = "auto"
    /// Whether the player's buttons go while you read.
    var barHides = true
    var barSeconds = 4.0
    /// How big the cover is in the player, in percent of the most there's room for.
    var coverSize = 100.0
    // the library
    var recentSearches: [String] = [], recentTiles: [Tile] = [], collections: [Kept] = [], pinned: [String] = [], pinnedSongs: [Track] = []
    /// Albums that are only in the Library because of your songs, and were taken out of it (see FromSongs).
    var hidden: [String] = []
    var libraryOrder = "added", libraryList = false, librarySections = SECTIONS.filter { $0 != "local" }, libraryAll = SECTIONS
    var taste = Taste(), hotList: String?, welcomed = false
    // covers
    var mixDots = true, mixDynamic = false, mixNames = true, listDots = false, listDynamic = false, listNames = true, mixOwn = false, mixImage: String?
    var genreDots = true, genreIcons = true, genreNames = true, genreDynamic = false, serviceCorner = true
    // colors
    var themeId: String?, ownThemes: [ColorTheme] = [], backdropMode = "album", backdropColor1 = "#3A2A8C", backdropColor2 = "#0E0B22", backdropMotion = true
    // playing
    var tapSong = "play", eqOwn: [EqCurve] = [], offlineMode = false, downloadLyrics = true, importCheck = true
    /// The song cache, in MB. 0 keeps none.
    var cacheLimitMb = 300
    var newMusic = true, newMusicFrom = "followed", showStats = false, showLocal = false
    var updatesAuto = false, skippedUpdate: String?
    /// How the internet is reached: "system", "none" or "own"; that one's address; and whether only YouTube goes through it.
    var proxyMode = "system", proxy = "", proxyOnlyYoutube = false
    /// Your own lossless files are played instead of the stream of the same song, and left as they are.
    var lossless = false
    /// Whether there's a circle behind play: "auto" (not on Liquid Glass), "circle" or "plain".
    var playLook = "auto"
    /// The buttons at the lower end of the player, in their order.
    static let BUTTONS = ["lyrics", "sound", "speakers", "devices", "sleep", "queue", "full", "playlist", "radio", "download", "share"]
    /// More don't fit next to each other.
    static let MOST_BUTTONS = 7
    var playerButtons = ["lyrics", "sound", "speakers", "devices", "sleep", "queue"]
    /// What's in the file and isn't known here.
    var rest: Json { get { kept.j } set { kept.j = newValue } }
    private var kept = Rest()
    private struct Rest: Hashable, Sendable { var j = Json.none; static func == (a: Rest, b: Rest) -> Bool { true }; func hash(into h: inout Hasher) {} }

    init() {}
    var halftone: Bool { look == "halftone" }
    var plainPlay: Bool { playLook == "plain" || playLook != "circle" && !halftone }

    /// What's done to the sound.
    func fx(_ own: Sound? = nil) -> Fx {
        let s = own ?? sound
        return Fx(speed: s.speed.clamped(0.5, 2), semitones: s.semitones.clamped(-12, 12), pitchFollows: s.pitchFollows, reverb: (s.reverb / 100).clamped(0, 1), room: s.room == "room" ? 0 : s.room == "space" ? 2 : 1, orbit: s.orbit,
            orbitSeconds: s.orbitSeconds.clamped(3, 30), eqOn: s.eqEnabled, eq: s.eqGains.map { $0.clamped(-12, 12) }, level: sameLoudness, levelTarget: loudnessLevel == "quiet" ? -19 : loudnessLevel == "loud" ? -11 : -14)
    }

    /// The upper color of Liquid glass's background for a theme.
    static func glassTop(_ main: RGB) -> RGB { let h = hslOf(main); return hsl(h.h, h.s < 0.2 ? h.s * 0.5 : h.s.clamped(0.35, 0.72), min(h.l, 0.42)) }
    func themed(_ th: ColorTheme?) -> Settings {
        var s = self
        guard let th else { s.themeId = "dynamic"; s.lookColorMode = "cover"; s.backdropMode = "album"; return s }
        s.themeId = th.id; s.lookColorMode = "theme"; s.lookColor = th.main; s.backdropMode = "color"
        s.backdropColor1 = Settings.glassTop(RGB(th.main) ?? .white).text
        s.backdropColor2 = th.second
        return s
    }

    /// What the Library can show, top to bottom.
    static let SECTIONS = ["playlists", "artists", "albums", "songs", "downloads", "local"]

    var json: Json {
        rest.with(sound.json).with(obj(["Look": look, "LookColorMode": lookColorMode, "LookColor": lookColor, "LightMode": lightMode, "Language": language, "BackdropTint": backdropTint, "BackdropBrightness": backdropBrightness, "HomeVisual": homeVisual,
            "PlayingMark": playingMark, "AudioQuality": audioQuality, "SameLoudness": sameLoudness, "LoudnessLevel": loudnessLevel, "PauseOnUnplug": pauseOnUnplug])).with(obj(["CinemaLyrics": lyrics.json, "TranslateLyrics": translateLyrics,
            "TranslateTo": translateTo, "LyricsFirst": lyricsFirst, "CinemaBarHides": barHides, "PhoneBarSeconds": barSeconds, "PhoneCover": coverSize, "RecentSearches": recentSearches, "RecentTiles": recentTiles, "SavedCollections": collections,
            "PinnedLibrary": pinned, "PinnedSongs": pinnedSongs, "HiddenAlbums": hidden])).with(obj(["PhoneLibraryOrder": libraryOrder, "LibraryList": libraryList, "LibrarySections": librarySections, "LibrarySectionOrder": libraryAll, "Taste": taste.json, "HotList": hotList,
            "Welcomed": welcomed, "MixDots": mixDots, "MixDynamic": mixDynamic, "MixNames": mixNames, "ListDots": listDots, "ListDynamic": listDynamic, "ListNames": listNames, "MixOwn": mixOwn, "MixImage": mixImage])).with(obj(["GenreDots": genreDots,
            "GenreIcons": genreIcons, "GenreNames": genreNames, "GenreDynamic": genreDynamic, "ServiceCorner": serviceCorner, "ThemeId": themeId, "OwnThemes": Json.array(ownThemes.map(\.json)), "BackdropMode": backdropMode,
            "BackdropColor1": backdropColor1, "BackdropColor2": backdropColor2, "BackdropMotion": backdropMotion, "DoubleClick": tapSong, "EqOwn": Json.array(eqOwn.map(\.json))])).with(obj(["OfflineMode": offlineMode, "DownloadLyrics": downloadLyrics,
            "ImportCheck": importCheck, "CacheLimitMb": cacheLimitMb, "NewMusic": newMusic, "NewMusicFrom": newMusicFrom, "ShowStats": showStats, "ShowLocal": showLocal, "UpdatesAuto": updatesAuto, "SkippedUpdate": skippedUpdate]))
            .with(obj(["ProxyMode": proxyMode, "Proxy": proxy, "ProxyOnlyYoutube": proxyOnlyYoutube, "Lossless": lossless, "PlayLook": playLook, "PhoneButtons": playerButtons]))
    }

    init(_ j: Json) {
        func s(_ k: String, _ to: inout String) { if let v = j[k].str { to = v } }
        func b(_ k: String, _ to: inout Bool) { if let v = j[k].bool { to = v } }
        func n(_ k: String, _ to: inout Double) { if let v = j[k].num { to = v } }
        s("Look", &look); s("LookColorMode", &lookColorMode); s("LookColor", &lookColor); s("LightMode", &lightMode); s("Language", &language)
        n("BackdropTint", &backdropTint); n("BackdropBrightness", &backdropBrightness); s("HomeVisual", &homeVisual); s("PlayingMark", &playingMark)
        if homeVisual == "circle" { homeVisual = "wave" }
        s("AudioQuality", &audioQuality); sound = .read(j); b("SameLoudness", &sameLoudness); s("LoudnessLevel", &loudnessLevel); b("PauseOnUnplug", &pauseOnUnplug)
        lyrics = .read(j["CinemaLyrics"]); b("TranslateLyrics", &translateLyrics); s("TranslateTo", &translateTo); s("LyricsFirst", &lyricsFirst); b("CinemaBarHides", &barHides); n("PhoneBarSeconds", &barSeconds); n("PhoneCover", &coverSize)
        recentSearches = j["RecentSearches"].strings; recentTiles = j["RecentTiles"].list.map { Tile($0) }; collections = j["SavedCollections"].list.map { Kept($0) }; pinned = j["PinnedLibrary"].strings; pinnedSongs = Track.list(j["PinnedSongs"]); hidden = j["HiddenAlbums"].strings
        s("PhoneLibraryOrder", &libraryOrder); b("LibraryList", &libraryList)
        if !j["LibrarySections"].isNull { librarySections = j["LibrarySections"].strings }
        libraryAll = j["LibrarySectionOrder"].strings.filter { Settings.SECTIONS.contains($0) }
        libraryAll += Settings.SECTIONS.filter { !libraryAll.contains($0) }
        taste = Taste(j["Taste"]); hotList = j["HotList"].str; b("Welcomed", &welcomed)
        b("MixDots", &mixDots); b("MixDynamic", &mixDynamic); b("MixNames", &mixNames); b("ListDots", &listDots); b("ListDynamic", &listDynamic); b("ListNames", &listNames); b("MixOwn", &mixOwn); mixImage = j["MixImage"].str
        b("GenreDots", &genreDots); b("GenreIcons", &genreIcons); b("GenreNames", &genreNames); b("GenreDynamic", &genreDynamic); b("ServiceCorner", &serviceCorner)
        themeId = j["ThemeId"].str; ownThemes = j["OwnThemes"].list.map(ColorTheme.read); s("BackdropMode", &backdropMode); s("BackdropColor1", &backdropColor1); s("BackdropColor2", &backdropColor2); b("BackdropMotion", &backdropMotion)
        s("DoubleClick", &tapSong); eqOwn = j["EqOwn"].list.map(EqCurve.read); b("OfflineMode", &offlineMode); b("DownloadLyrics", &downloadLyrics); b("ImportCheck", &importCheck)
        if let v = j["CacheLimitMb"].int { cacheLimitMb = v }
        b("NewMusic", &newMusic); s("NewMusicFrom", &newMusicFrom); b("ShowStats", &showStats); b("ShowLocal", &showLocal); b("UpdatesAuto", &updatesAuto); skippedUpdate = j["SkippedUpdate"].str
        s("ProxyMode", &proxyMode); s("Proxy", &proxy); b("ProxyOnlyYoutube", &proxyOnlyYoutube); b("Lossless", &lossless); s("PlayLook", &playLook)
        if !j["PhoneButtons"].isNull { playerButtons = Array(j["PhoneButtons"].strings.filter { Settings.BUTTONS.contains($0) }.unique { $0 }.prefix(Settings.MOST_BUTTONS)) }
        rest = j
    }
}
