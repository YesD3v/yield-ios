// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// Which type of music an artist makes. Everything Yield picks for you goes by it; what you open or search for yourself isn't touched.
enum Styles {
    /// Every type of music told apart, the biggest first.
    static let all = ["Hip-hop", "Pop", "R&B and soul", "Rock", "Alternative", "Dance", "Latin", "Country", "Afrobeats", "K-pop", "Metal", "Reggae", "Folk", "Jazz", "Blues",
        "Classical", "Gospel", "Indian", "J-pop", "Soundtracks", "Ambient", "Holiday", "Kids", "World"]
    private static let known_ = Set(all)

    /// Words in a genre's name, the more telling ones first ("Christian Rap" is gospel, "Latin Jazz" is Latin).
    private static let WORDS: [(String, [String])] = ([
        ("K-pop", "k-pop|kpop|korean"), ("J-pop", "j-pop|jpop|j-rock|anime|japan|kayokyoku|enka"), ("Gospel", "christian|gospel|worship|praise"),
        ("Holiday", "holiday|christmas"), ("Kids", "children|kids|family|lullab|sing-along"), ("Soundtracks", "soundtrack|score|musicals|video game|bande originale"),
        ("Latin", "latin|reggaeton|mexican|música|salsa|bachata|cumbia|bolero|tejano|flamenco|brazil|sertanejo|mpb|samba|pagode|corrido|urbano"),
        ("Afrobeats", "afro|africa|amapiano|highlife|alté"), ("Reggae", "reggae|dancehall|caribbean|soca|lovers rock|ska"),
        ("Indian", "india|bollywood|punjabi|tamil|telugu|hindi|bhojpuri|haryanvi|devotional|ghazal|sufi|malayalam|kannada|marathi|bengali|urdu|desi"),
        ("Hip-hop", "hip-hop|hip hop|rap|drill|grime"), ("Metal", "metal"), ("Alternative", "alternative|indie|punk|emo|grunge|new wave|goth|shoegaze|college rock|britpop"),
        ("Country", "country|bluegrass|americana|honky"), ("R&B and soul", "r&b|soul|funk|motown|disco|doo wop"), ("Jazz", "jazz|bop|swing|big band|ragtime|dixieland"),
        ("Blues", "blues"), ("Classical", "classical|opera|orchestra|baroque|chamber|choral|symphon|renaissance|minimalism"),
        ("Folk", "folk|singer/songwriter|songwriter|acoustic|celtic"), ("Ambient", "new age|ambient|meditation|healing|relax|nature|environmental|instrumental|easy listening"),
        ("Dance", "dance|electro|électro|house|techno|trance|dubstep|drum|jungle|bass|garage|breakbeat|downtempo|rave|edm"), ("Rock", "rock|surf|psychedelic"),
        ("Pop", "pop|adult contemporary|vocal|chanson|schlager|variété"), ("World", "world|worldwide|monde|arabic|turkish|middle east|polynesian|francophone|fado|russian"),
    ] as [(String, String)]).map { ($0.0, $0.1.cut("|")) }

    private static let NUMBERS = ["18": "Hip-hop", "14": "Pop", "23": "Pop", "15": "R&B and soul", "21": "Rock", "20": "Alternative", "17": "Dance", "7": "Dance", "12": "Latin", "1122": "Latin", "6": "Country", "51": "K-pop", "1153": "Metal",
        "24": "Reggae", "10": "Folk", "11": "Jazz", "2": "Blues", "5": "Classical", "9": "Classical", "22": "Gospel", "1262": "Indian", "27": "J-pop", "28": "J-pop", "29": "J-pop", "30": "J-pop", "16": "Soundtracks", "13": "Ambient",
        "25": "Ambient", "8": "Holiday", "4": "Kids", "19": "World"]
    /// Apple's own numbers for its genres (their names come in each country's language).
    static func byNumber(_ id: String) -> String? { NUMBERS[id] }

    /// The type of music a genre's name belongs to; nil if it isn't one (a mood, say).
    static func match(_ genre: String) -> String? { let g = genre.lowercased(); return WORDS.first { $0.1.contains { g.contains($0) } }?.0 }

    private struct Known { var style: String; var at: String }
    /// Artist to (type, when it was asked); the type is empty when Apple doesn't know the artist.
    private static let known = Guarded<[String: Known]>(Dictionary(Store.load("artist-styles.json").map.map { ($0.key, Known(style: $0.value["Style"].str ?? "", at: $0.value["AtUtc"].str ?? "")) }, uniquingKeysWith: { $1 }))
    private static var restUntil = Date.distantPast

    private static func first(_ artist: String) -> String { artist.before(",").trimmed }

    /// What's remembered of the (first) artist, without asking anyone.
    static func of(_ artist: String) -> String? { let s = known.with { $0[first(artist).lowercased()]?.style }; return s.flatMap { known_.contains($0) ? $0 : nil } }

    /// Neither YouTube nor Spotify says it on its public pages, so Apple Music's public search is asked, once per artist.
    @discardableResult static func lookUp(_ artist: String) async -> String? {
        let name = first(artist), key = name.lowercased()
        if key.isEmpty || key == "various artists" || key == "unknown artist" { return nil }
        if known.with({ $0[key] != nil }) || restUntil > Date() { return of(name) }
        let v: Json
        do { v = try await Net.json("https://itunes.apple.com/search?media=music&entity=musicArtist&country=us&limit=5&term=\(Net.escape(name))") } catch {
            if case Trouble.status(let c) = error, c == 403 || c == 429 { restUntil = Date().addingTimeInterval(120) } // too many at once: later
            return nil
        }
        let found = v["results"].list
        // The artist with that very name; failing that, whatever the search thinks is closest.
        let hit = found.first { squash($0["artistName"].str ?? "") == squash(name) } ?? found.first
        let genre = hit?["primaryGenreName"].str
        let style = hit?["primaryGenreId"].long.flatMap { byNumber("\($0)") } ?? genre.map { match($0) ?? "World" }
        known.with { k in
            if k.count >= 3000 { for (old, _) in k.sorted(by: { $0.value.at < $1.value.at }).prefix(200) { k[old] = nil } }
            k[key] = Known(style: style ?? "", at: Store.now())
        }
        return style
    }

    /// Looks up the ones that aren't known yet, unhurried.
    static func learn(_ artists: [String], _ most: Int) async {
        let wanted = Array(artists.filter { a in !known.with { $0[first(a).lowercased()] != nil } }.prefix(most))
        if wanted.isEmpty { return }
        for pair in wanted.chunks(2) {
            _ = await each(pair, atOnce: 2) { await lookUp($0) ?? "" }
            if Net.offline || restUntil > Date() { break }
            try? await Task.sleep(nanoseconds: 160_000_000)
        }
        Store.save("artist-styles.json") { Json.object(.init(known.value.map(\.key), known.value.map { obj(["Style": $0.value.style, "AtUtc": $0.value.at]) })) }
    }
}

/// What you're not interested in.
enum Not {
    /// Stored by number.
    enum What: Int, Sendable { case song, artist, album, style, tile }

    struct Entry: Hashable, Sendable {
        var kind: What
        /// What it's recognized by.
        var key: String
        var name: String
        /// For the list in Settings: whose song or album it is.
        var detail = ""
        /// A song's own id as well, so it's known by that too.
        var id: String?
        var at = ""
        func same(_ o: Entry) -> Bool { kind == o.kind && key.lowercased() == o.key.lowercased() }
        var shown: String { kind == .style ? t(name) : name }
        /// What it's called when devices tell each other.
        var called: String { "\(kind.rawValue)|\(key.lowercased())" }
        var json: Json { obj(["Kind": kind.rawValue, "Key": key, "Name": name, "Detail": detail, "Id": id, "AtUtc": at]) }
    }

    /// "artist|title", without "(feat. …)" and other extras, so other versions of a song count too.
    static func titleKey(_ title: String, _ artist: String) -> String {
        var s = title
        if let i = s.firstIndex(where: { $0 == "(" || $0 == "[" }), i > s.startIndex { s = String(s[..<i]) }
        if let r = s.range(of: " - "), r.lowerBound > s.startIndex { s = String(s[..<r.lowerBound]) }
        return "\(artist.before(",").trimmed)|\(s.trimmed)".lowercased()
    }
    private static func artistKey(_ a: String) -> String { a.trimmed.lowercased() }
    private static let EXTRA = Pattern("(?i)\\s*[(\\[][^)\\]]*[)\\]]|\\s+-\\s+(single|ep)$")
    /// "artist|album", editions of an album counting as the same one.
    private static func albumKey(_ album: String, _ artist: String) -> String { "\(split(artist).first?.lowercased() ?? "")|\((EXTRA.replace(album, "").trimmed.some ?? album).lowercased())" }

    private static let ONE_ACT = Pattern("(?i)tyler, the creator|earth, wind & fire|crosby, stills(,| &) nash( & young)?|emerson, lake & palmer|peter, paul (&|and) mary|blood, sweat & tears|simon & garfunkel|(daryl )?hall & (john )?oates|mumford & sons|macklemore & ryan lewis|iron & wine|brooks & dunn|above & beyond|angus & julia stone|sam & dave|ike & tina turner|captain & tennille|belle & sebastian|matt & kim|marina & the diamonds|coheed & cambria")
    private static let FEAT = Pattern("(?i)\\s+(?:feat|ft)\\.?\\s+")
    private static let ON_THEIR_OWN = ["weeknd", "game", "kid laroi", "chainsmokers", "alchemist", "neptunes", "notorious", "roots", "black eyed peas", "lonely island", "neighbourhood", "1975", "marías", "avalanches"]

    /// Everyone credited on a song: "A, B & C" is three artists ("Tyler, The Creator" is one, and so is "Bob Marley & The Wailers").
    static func split(_ artists: String) -> [String] {
        if !artists.contains(where: { $0 == "," || $0 == "&" }), !artists.lowercased().contains(" f") { return artists.trimmed.some.map { [$0] } ?? [] }
        let n = NSMutableString(string: artists)
        for m in ONE_ACT.all(artists as NSString).reversed() { n.replaceCharacters(in: m.at, with: m.groups[0].replacingOccurrences(of: ",", with: "\u{1}").replacingOccurrences(of: "&", with: "\u{2}")) }
        let text = FEAT.replace(n as String, ",")
        // In a list the "&" before the last name is only an "and". Between two names it may be one act's, unless the second is somebody in their own right.
        let list = text.contains(",")
        var out: [String] = []
        for part in text.cut(",") {
            var names: [String] = []
            for piece in part.cut(" & ") {
                let p = piece.trimmed.lowercased()
                let theirs = p.hasPrefix("the ") && !ON_THEIR_OWN.contains { p.dropFirst(4).hasPrefix($0) } || ["his ", "her ", "friends"].contains { p.hasPrefix($0) }
                if !list, theirs, let last = names.last { names[names.count - 1] = "\(last) & \(piece)" } else { names.append(piece) }
            }
            for n in names {
                let name = n.replacingOccurrences(of: "\u{1}", with: ",").replacingOccurrences(of: "\u{2}", with: "&").trimmed
                if !name.isEmpty, !out.contains(where: { $0.lowercased() == name.lowercased() }) { out.append(name) }
            }
        }
        return out
    }

    private static let KINDS: [TileKind: String] = [.track: "Track", .mix: "Mix", .album: "MusicAlbum", .artist: "MusicArtist", .playlist: "MusicPlaylist", .category: "MusicCategory", .spotAlbum: "Album", .spotArtist: "Artist", .named: "NamedAlbum"]
    private static func tileKey(_ i: Tile) -> String { "\(KINDS[i.kind]!):\(i.id ?? i.title)" }
    /// "Album · Kanye West · 2007"
    private static func byWhom(_ i: Tile) -> String { i.by.some ?? i.subtitle.cut(" · ").first { !["Album", "Single", "EP"].contains($0) && Int($0) == nil } ?? "" }

    /// Everything turned down, as sets to look things up in. It doesn't change, so any thread may use it.
    final class Rules: Sendable {
        private let songs: Set<String>, artists: Set<String>, albums: Set<String>, styles: Set<String>, tiles: Set<String>
        /// The main artists of the songs turned down: each one counts against them a little.
        let songArtists: [String]
        init(_ entries: [Entry], _ old: Set<String>) {
            func of(_ k: What) -> [String] { entries.filter { $0.kind == k }.map { k == .style || k == .tile ? $0.key : $0.key.lowercased() } }
            songs = Set(of(.song)).union(old).union(entries.compactMap(\.id))
            artists = Set(of(.artist)); albums = Set(of(.album)); styles = Set(of(.style)); tiles = Set(of(.tile))
            songArtists = entries.filter { $0.kind == .song }.compactMap { split($0.detail).first }
        }
        var hasStyles: Bool { !styles.isEmpty }
        func style(_ s: String?) -> Bool { s.map { styles.contains($0) } ?? false }
        /// The artist, or the type of music they make (as far as that's known).
        func artist(_ a: String) -> Bool { artists.contains(artistKey(a)) || hasStyles && style(Styles.of(a)) }
        private func anyone(_ a: String) -> Bool { !artists.isEmpty && split(a).contains { artists.contains(artistKey($0)) } }
        private func album(_ album: String, _ artist: String) -> Bool { !albums.isEmpty && !album.isEmpty && albums.contains(albumKey(album, artist)) }
        /// Whether anything about the song was turned down: itself, anyone on it, its album or its type of music.
        func song(_ s: Track) -> Bool { !songs.isEmpty && (songs.contains(s.key) || songs.contains(titleKey(s.title, s.artist))) || album(s.album, s.artist) || anyone(s.artist) || hasStyles && style(Styles.of(s.artist)) }
        func tile(_ i: Tile) -> Bool {
            if tiles.contains(tileKey(i)) || Ai.hides(i) { return true }
            switch i.kind {
            case .track: return i.song.map(song) ?? false
            case .artist, .spotArtist: return artist(i.title)
            case .album, .spotAlbum, .named: let by = byWhom(i); return album(i.title, by) || anyone(by) || hasStyles && style(Styles.of(by))
            case .category: return style(Styles.match(i.title))
            default: return false
            }
        }
    }

    private static var old = Set<String>()
    private(set) static var entries: [Entry] = []
    private(set) static var rules = Rules([], [])

    static func open() {
        (entries, old) = read(Store.load("not-interested.json"))
        rules = Rules(entries, old)
    }
    private static func read(_ j: Json) -> ([Entry], Set<String>) {
        (j["Entries"].list.map { Entry(kind: What(rawValue: ($0["Kind"].int ?? 0).clamped(0, 4))!, key: $0["Key"].str ?? "", name: $0["Name"].str ?? "", detail: $0["Detail"].str ?? "", id: $0["Id"].str, at: $0["AtUtc"].str ?? "") }, Set(j["Songs"].strings))
    }
    static var json: Json { obj(["Entries": Json.array(entries.map(\.json)), "Songs": Array(old)]) }
    /// What somebody turned down on another device of theirs is turned down here, too.
    static func bring(_ j: Json) { let (e, s) = read(j); change(entries + e.filter { x in !x.key.isEmpty && !entries.contains { $0.same(x) } }, old.union(s)) }
    /// Only that, and nothing else.
    static func put(_ j: Json) { let (e, s) = read(j); change(e, s) }
    /// One thing that was turned down on another device, or allowed again.
    static func one(_ called: String, _ j: Json?) {
        let new = j.flatMap { read(obj(["Entries": Json.array([$0])])).0.first }.flatMap { $0.called == called ? $0 : nil }
        change((new.map { [$0] } ?? []) + entries.filter { $0.called != called }, old)
    }
    private static func change(_ to: [Entry], _ songs: Set<String>) {
        entries = to
        old = songs
        rules = Rules(to, songs)
        Store.save("not-interested.json") { obj(["Entries": Json.array(to.map(\.json)), "Songs": Array(songs)]) }
    }
    static func add(_ e: Entry) { var n = e; n.at = Store.now(); change([n] + entries.filter { !$0.same(e) }, old) }
    static func remove(_ e: Entry) { let left = entries.filter { !$0.same(e) }; change(left, left.contains { $0.kind == .song && $0.id == nil } ? old : []) }
    static func clear() { change([], []) }

    private static func style(_ artist: String) -> [Entry] { Styles.of(artist).map { [Entry(kind: .style, key: $0, name: $0)] } ?? [] }

    /// What can be turned down about a song: itself, everyone on it, its album, and its type of music if that's known.
    static func about(_ s: Track) -> [Entry] {
        [Entry(kind: .song, key: titleKey(s.title, s.artist), name: s.title, detail: s.artist, id: s.key)] + split(s.artist).prefix(5).map { Entry(kind: .artist, key: artistKey($0), name: $0) }
            + (s.album.isEmpty || s.album == "YouTube" ? [] : [Entry(kind: .album, key: albumKey(s.album, s.artist), name: s.album, detail: s.primaryArtist)]) + style(s.artist)
    }
    static func about(_ i: Tile) -> [Entry] {
        switch i.kind {
        case .track: return i.song.map { about($0) } ?? []
        case .artist, .spotArtist: return [Entry(kind: .artist, key: artistKey(i.title), name: i.title)] + style(i.title)
        case .album, .spotAlbum, .named: let by = byWhom(i); return [Entry(kind: .album, key: albumKey(i.title, by), name: i.title, detail: by)] + split(by).prefix(4).map { Entry(kind: .artist, key: artistKey($0), name: $0) } + style(by)
        case .category: return Styles.match(i.title).map { [Entry(kind: .style, key: $0, name: $0)] } ?? []
        case .mix, .playlist: return [Entry(kind: .tile, key: tileKey(i), name: i.title, detail: i.kind == .mix ? "Mix" : "Playlist")]
        }
    }
}

/// How Home, mixes and what plays next are picked (Settings, Recommendations). As it comes, everything is in the middle.
struct Taste: Hashable, Sendable {
    var fresh = 50.0, depth = 50.0
    var reach = "normal", repeats = "normal", pace = "normal"
    var explicit = true
    var mixLength = 30
    var usePlays = true, useSkips = true, useLiked = true, usePlaylists = true
    /// Types of music to play more or less of: "more" or "less". (None at all is a thing turned down.)
    var styles: [String: String] = [:]
    var hiddenRows: [String] = []
    var newPicks = "daily", charts = ""
    var keepPlaying = true, freshShuffle = true, smartShuffle = true
    var smartEvery = 2
    /// What's made with AI: kept out of what Yield finds, marked in the library, and the ones of artists on a list as well.
    var aiHide = true, aiTag = true, aiList = false
    /// Songs and artists that were skipped too often and got another chance, and when.
    var again: [String: String] = [:]

    /// The part of a mix that's new to you: 40% as it comes.
    var share: Double { fresh <= 50 ? fresh / 50 * 0.4 : 0.4 + (fresh - 50) / 50 * 0.6 }
    func by(_ what: String, _ low: Double, _ high: Double, _ usual: Double) -> Double { ["close", "slow", "little"].contains(what) ? low : ["far", "quick", "lots"].contains(what) ? high : usual }
    var perNewArtist: Int { Int(by(repeats, 1, 5, 2)) }
    func perArtist(_ size: Int) -> Int { repeats == "little" ? max(size / 8, 2) : .max }
    /// How much a song counts for its place in an artist's most played ones (0 is the top one).
    func popularity(_ rank: Int) -> Double { pow(1 / (1 + 0.35 * Double(rank)), depth <= 50 ? 1 + (50 - depth) / 50 * 1.3 : 1 - (depth - 50) / 50 * 1.7) }
    func fame(_ listeners: Int64) -> Double { depth == 50 || listeners <= 0 ? 1 : pow(Double(listeners) / 2e6, (50 - depth) / 50 * 0.35).clamped(0.15, 6) }
    func allows(_ s: Track) -> Bool { (explicit || s.explicit != true) && !Not.rules.song(s) && !Ai.hides(s) && !(useSkips && Habits.now.out(s)) }
    /// More, less or as usual of an artist, by the type of music they make; 0 if that or the artist was turned down.
    func weight(_ artist: String) -> Double {
        if Not.rules.artist(artist) { return 0 }
        let skipped = useSkips ? Habits.now.artist(artist) : 1
        switch Styles.of(artist).flatMap({ styles[$0] }) { case "more"?: return 3 * skipped; case "less"?: return 0.3 * skipped; default: return skipped }
    }
    /// Only then do the artists' types of music have to be known.
    var byStyle: Bool { !styles.isEmpty || Not.rules.hasStyles }

    var json: Json {
        obj(["Fresh": fresh, "Depth": depth, "Reach": reach, "Repeats": repeats, "Pace": pace, "Explicit": explicit, "MixLength": mixLength, "UsePlays": usePlays, "UseSkips": useSkips, "UseLiked": useLiked, "UsePlaylists": usePlaylists,
             "Styles": styles, "HiddenRows": hiddenRows, "NewPicks": newPicks, "Charts": charts, "KeepPlaying": keepPlaying, "FreshShuffle": freshShuffle, "SmartShuffle": smartShuffle, "SmartEvery": smartEvery, "AiHide": aiHide, "AiTag": aiTag, "AiList": aiList, "Again": again])
    }
}
extension Taste {
    init(_ j: Json) {
        let d = Taste()
        self.init(fresh: j["Fresh"].num ?? d.fresh, depth: j["Depth"].num ?? d.depth, reach: j["Reach"].str ?? d.reach, repeats: j["Repeats"].str ?? d.repeats, pace: j["Pace"].str ?? d.pace, explicit: j["Explicit"].bool ?? true,
            mixLength: j["MixLength"].int ?? d.mixLength, usePlays: j["UsePlays"].bool ?? true, useSkips: j["UseSkips"].bool ?? true, useLiked: j["UseLiked"].bool ?? true, usePlaylists: j["UsePlaylists"].bool ?? true,
            styles: Dictionary(j["Styles"].map.compactMap { k, v in v.str.map { (k, $0) } }, uniquingKeysWith: { $1 }), hiddenRows: j["HiddenRows"].strings, newPicks: j["NewPicks"].str ?? d.newPicks, charts: j["Charts"].str ?? "",
            keepPlaying: j["KeepPlaying"].bool ?? true, freshShuffle: j["FreshShuffle"].bool ?? true, smartShuffle: j["SmartShuffle"].bool ?? true, smartEvery: j["SmartEvery"].int ?? 2, aiHide: j["AiHide"].bool ?? true, aiTag: j["AiTag"].bool ?? true, aiList: j["AiList"].bool ?? false, again: Dictionary(j["Again"].map.compactMap { k, v in v.str.map { (k, $0) } }, uniquingKeysWith: { $1 }))
    }
}
