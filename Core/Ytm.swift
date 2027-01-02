// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// YouTube Music, through the API its own website uses: search, artists, albums, playlists, charts, moods and radio. No account and
/// no key. Songs from here play the exact upload it lists.
enum Ytm {
    private static let SONGS = "EgWKAQIIAWoKEAkQBRAKEAMQBA=="
    private static let ARTISTS = "EgWKAQIgAWoKEAkQBRAKEAMQBA=="
    private static let ALBUMS = "EgWKAQIYAWoKEAkQBRAKEAMQBA=="
    private static let FEATURED = "EgeKAQQoADgBagwQDhAKEAMQBRAJEAQ="
    private static let COMMUNITY = "EgeKAQQoAEABagoQCRAFEAoQAxAE"

    static func post(_ endpoint: String, _ body: Json) async throws -> Json { try await web("music.youtube.com", endpoint, "WEB_REMIX", body) }

    /// Who YouTube's websites take this app for: a number out of their first answer, which a browser sends back with every question after that. Without it every question looks
    /// like somebody else's first one, and a connection with many of those is turned away sooner. It's kept for the next start, for a week.
    private static let guest = Guarded<String?>({
        let j = Store.load("web-visitor.json"), since = Date().timeIntervalSince1970 - (j["at"].num ?? 0)
        return since >= 0 && since < 7 * 86_400 ? j["v"].str?.some : nil
    }())

    /// What was searched for lately: the same words again aren't another question.
    private static let had = Guarded<[String: (at: Double, what: any Sendable)]>([:])
    static func lately<T: Sendable>(_ words: String, _ keep: (T) -> Bool, _ ask: () async throws -> T) async rethrows -> T {
        if let h = had.with({ $0[words] }), Pace.now - h.at < 6 * 3600, let what = h.what as? T { return what }
        let new = try await ask()
        if keep(new) { had.with { $0[words] = (Pace.now, new); if $0.count > 96, let old = $0.min(by: { $0.value.at < $1.value.at })?.key { $0[old] = nil } } }
        return new
    }

    /// The website's version of a day, as it names it itself.
    static func version(_ client: String, _ now: Date) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        let d = c.dateComponents([.year, .month, .day], from: now), day = String(format: "%04d%02d%02d", d.year!, d.month!, d.day!)
        return client == "WEB" ? "2.\(day).00.00" : "1.\(day).01.00"
    }

    /// Asks one of YouTube's websites something, as a browser does: in the website's version of today. Which country that's from isn't said: YouTube
    /// goes by the connection, and "US" for everybody was wrong for most.
    static func web(_ host: String, _ endpoint: String, _ client: String, _ body: Json) async throws -> Json {
        let me = guest.value
        var who = obj(["clientName": client, "clientVersion": version(client, Date()), "hl": "en"])
        if let me { who = who.with(obj(["visitorData": me])) }
        do {
            let answer = try await Net.post("https://\(host)/youtubei/v1/\(endpoint)?prettyPrint=false", body.with(obj(["context": obj(["client": who])])), [("Origin", "https://\(host)")])
            if me == nil, let v = answer.at("/responseContext/visitorData").str?.some {
                guest.value = v
                let at = Date().timeIntervalSince1970
                Store.save("web-visitor.json") { obj(["at": at, "v": v]) }
            }
            return answer
        } catch Trouble.status(403) where me != nil {
            // (One that isn't welcome any more isn't kept for a week.)
            guest.value = nil
            throw Trouble.status(403)
        }
    }
    private static func browseRaw(_ id: String, _ params: String? = nil) async throws -> Json {
        try await post("browse", params?.some.map { obj(["browseId": id, "params": Net.unescape($0)]) } ?? obj(["browseId": id]))
    }

    // MARK: - reading its answers

    static func text(_ v: Json) -> String { v["simpleText"].str ?? v["runs"].list.map { $0["text"].str ?? "" }.joined() }

    static func duration(_ s: String) -> Double? {
        let parts = s.trimmed.cut(":")
        guard (2...3).contains(parts.count), parts.allSatisfy(\.isDigits) else { return nil }
        return parts.reduce(0) { $0 * 60 + (Double($1) ?? 0) }
    }

    /// The same picture in another size (Google's servers make any).
    static func sized(_ url: String, _ size: Int) -> String {
        guard url.contains("googleusercontent.com") || url.contains("ggpht.com"), let at = url.lastIndex(of: "=") else { return url }
        let head = String(url[..<at]), tail = String(url[at...])
        let rest = tail.after("-", or: "")
        if tail.hasPrefix("=w") { let more = rest.after("-", or: ""); return "\(head)=w\(size)-h\(size)" + (more.isEmpty ? "" : "-\(more)") }
        if tail.hasPrefix("=s") { return rest.isEmpty ? "\(head)=s\(size)" : "\(head)=s\(size)-\(rest)" }
        return url
    }

    private static func image(_ v: Json, _ size: Int) -> String? {
        guard let url = v.find("thumbnails")?.list.last?["url"].str else { return nil }
        return sized(url.hasPrefix("//") ? "https:\(url)" : url, size)
    }

    /// A picture that's much wider than it's high.
    private static func wide(_ v: Json) -> String? {
        let all = (v.find("thumbnails")?.list ?? []).compactMap { t -> (Double, String)? in
            guard let w = t["width"].num, let h = t["height"].num, h > 0, w / h >= 1.7, let u = t["url"].str else { return nil }
            return (w, u)
        }.sorted { $0.0 < $1.0 }
        return (all.first { $0.0 >= 1080 } ?? all.last)?.1
    }

    private static func browseId(_ nav: Json) -> String? { nav.at("/browseEndpoint/browseId").str }
    private static func pageType(_ nav: Json) -> String { nav.at("/browseEndpoint/browseEndpointContextSupportedConfigs/browseEndpointContextMusicConfig/pageType").str ?? "" }
    private static let ARTIST = "MUSIC_PAGE_TYPE_ARTIST", CHANNEL = "MUSIC_PAGE_TYPE_USER_CHANNEL", ALBUM = "MUSIC_PAGE_TYPE_ALBUM"

    /// Splits runs at the " • " between them.
    private static func segments(_ runs: Json) -> [[Json]] {
        var out: [[Json]] = [[]]
        for r in runs.list { if r["text"].str?.trimmed == "•" { out.append([]) } else { out[out.count - 1].append(r) } }
        return out.filter { !$0.isEmpty }
    }
    private static func joined(_ seg: [Json]) -> String { seg.map { $0["text"].str ?? "" }.joined().trimmed }

    /// The artists in a piece of a line, each with their page.
    private static func credits(_ seg: [Json]) -> [Credit] {
        // (Some have no page, and are only words between the others: then the line itself says who's there.)
        if seg.contains(where: { r in r["navigationEndpoint"].isNull && r["text"].str.map { ![",", "&", "", "and"].contains($0.trimmed) } ?? false }) { return [] }
        return seg.filter { [ARTIST, CHANNEL].contains(pageType($0["navigationEndpoint"])) }.compactMap { r in r["text"].str.map { Credit(name: $0.trimmed, id: browseId(r["navigationEndpoint"])) } }
    }
    private static func firstId(_ seg: [Json]) -> String? { seg.lazy.compactMap { browseId($0["navigationEndpoint"]) }.first }
    private static func isCount(_ s: String) -> Bool { ["like", "likes", "plays", "views", "play", "view"].contains(s.trimmed.afterLast(" ")) }
    private static func isYear(_ s: String) -> Bool { s.count == 4 && s.isDigits }

    /// What an album's own page knows about every one of its songs.
    private struct Around { var artist = "", artistId: String?, album = "", albumId: String?, cover: String? }

    private static func toTrack(_ kind: String, _ n: Json, _ around: Around = Around()) -> Track? {
        if kind == "musicTwoRowItemRenderer" {
            guard let id = n.at("/navigationEndpoint/watchEndpoint/videoId").str else { return nil }
            let segs = segments(n["subtitle"]["runs"])
            let seg = segs.first { $0.contains { pageType($0["navigationEndpoint"]) == ARTIST } } ?? segs.first ?? []
            return Track(title: text(n["title"]), artist: joined(seg), image: image(n["thumbnailRenderer"], 300), youtubeId: id, artistId: firstId(seg), artists: credits(seg))
        }
        guard kind == "musicResponsiveListItemRenderer",
              let id = n.at("/playlistItemData/videoId").str ?? n.at("/overlay/musicItemThumbnailOverlayRenderer/content/musicPlayButtonRenderer/playNavigationEndpoint/watchEndpoint/videoId").str else { return nil }
        let cols = n["flexColumns"].list
        if cols.isEmpty || browseId(n["navigationEndpoint"]) != nil { return nil } // an artist, an album or a playlist
        func col(_ c: Json) -> Json { c["musicResponsiveListItemFlexColumnRenderer"]["text"] }
        var artist: String?, album: String?, loose: String?, artistId: String?, albumId: String?
        var artists: [Credit] = []
        var length = 0.0, plays = ""
        for c in cols.indices.dropFirst() {
            for seg in segments(col(cols[c])["runs"]) {
                let words = joined(seg)
                if words.isEmpty { continue }
                let kinds = seg.map { pageType($0["navigationEndpoint"]) }
                if kinds.contains(ARTIST) || kinds.contains(CHANNEL) {
                    if artist == nil {
                        artistId = seg.first { pageType($0["navigationEndpoint"]) == ARTIST }.flatMap { browseId($0["navigationEndpoint"]) }
                        artists = credits(seg)
                        artist = words
                    }
                } else if kinds.contains(ALBUM) {
                    albumId = firstId(seg)
                    album = words
                } else if let d = duration(words) { length = d }
                else if words.hasSuffix(" plays") { plays = words }
                else if !["Song", "Video", "Episode"].contains(words), !isCount(words), !isYear(words), c == 1, loose == nil { loose = words }
            }
        }
        for f in n["fixedColumns"].list { if let d = duration(text(f["musicResponsiveListItemFixedColumnRenderer"]["text"])) { length = d } }
        return Track(title: text(col(cols[0])), artist: artist ?? loose ?? around.artist, album: album ?? around.album, duration: length,
            explicit: n["badges"].findAll("iconType").contains { $0.str == "MUSIC_EXPLICIT_BADGE" }, image: image(n["thumbnail"], 300) ?? around.cover, youtubeId: id,
            artistId: artist == nil ? around.artistId : artistId, albumId: album == nil ? around.albumId : albumId, artists: artists, plays: plays)
    }

    /// Yield's own cover for a playlist made by YouTube itself (its charts, its moods and genres).
    private static func ownCover(_ id: String, _ title: String, _ by: String) -> String? {
        let chart = by.contains("YouTube Charts") || id.hasPrefix("VLPL4fGSI1pDJn")
        let own = chart || id.hasPrefix("VLRDCLAK") || by.contains("YouTube Music")
        return own && !title.isEmpty ? "\(chart ? "chart" : "list"):\(id)|\(title)" : nil
    }

    private static func tileKind(_ nav: Json) -> TileKind? {
        switch pageType(nav) { case ALBUM: return .album; case ARTIST: return .artist; case "MUSIC_PAGE_TYPE_PLAYLIST": return .playlist; default: return nil }
    }

    private static func toTile(_ kind: String, _ n: Json) -> Tile? {
        let nav = n["navigationEndpoint"]
        switch kind {
        case "musicNavigationButtonRenderer":
            let to = n["clickCommand"]["browseEndpoint"], name = text(n["buttonText"])
            guard let id = to["browseId"].str else { return nil }
            return Tile(kind: .category, title: name, image: "genre:\(name)", id: id, params: to["params"].str, color: n.at("/solid/leftStripeColor").int)
        case "musicTwoRowItemRenderer":
            guard let id = browseId(nav), let k = tileKind(nav) else { return nil }
            let title = text(n["title"]), subtitle = text(n["subtitle"]).replacingOccurrences(of: " • ", with: " · ")
            return Tile(kind: k, title: title, subtitle: subtitle, image: ownCover(id, title, subtitle) ?? image(n["thumbnailRenderer"], 400), id: id)
        case "musicResponsiveListItemRenderer":
            func col(_ i: Int) -> String { text(n["flexColumns"][i]["musicResponsiveListItemFlexColumnRenderer"]["text"]) }
            guard let id = browseId(nav), let k = tileKind(nav) else { return nil }
            return Tile(kind: k, title: col(0), subtitle: about(col(1)), image: image(n["thumbnail"], 400), id: id)
        default: return nil
        }
    }

    /// "Artist • 206M monthly audience": what it is can be seen. ("Album" stays: it may be a single.)
    private static func about(_ sub: String) -> String {
        var parts = sub.cut(" • ")
        if parts.count > 1, parts[0] == "Artist" || parts[0] == "Playlist" { parts.removeFirst() }
        return parts.joined(separator: " · ")
    }

    /// What's inside each entry of a list ({"musicTwoRowItemRenderer": {...}}).
    private static func items(_ contents: Json) -> [(String, Json)] { contents.list.compactMap { $0.map.first.map { ($0.key, $0.value) } } }

    /// Rows of tiles, in the order they're on the page.
    private static func shelves(_ v: Json) -> [Shelf] {
        var found: [(String, Json)] = []
        func walk(_ v: Json) {
            switch v {
            case .object:
                for (k, x) in v.map {
                    switch k {
                    case "musicCarouselShelfRenderer", "gridRenderer": found.append((k, x))
                    case "musicShelfRenderer", "musicPlaylistShelfRenderer": break
                    default: walk(x)
                    }
                }
            case .array(let a): a.forEach(walk)
            default: break
            }
        }
        walk(v)
        return found.compactMap { key, shelf in
            let h = shelf["header"]
            let header = h["musicCarouselShelfBasicHeaderRenderer"].there ?? h["gridHeaderRenderer"]
            let more = header.at("/moreContentButton/buttonRenderer/navigationEndpoint/browseEndpoint").there ?? header.at("/title/runs/0/navigationEndpoint/browseEndpoint")
            var tiles: [Tile] = [], songs: [Track] = []
            for (k, n) in items(shelf["contents"].there ?? shelf["items"]) {
                if let tile = toTile(k, n) { tiles.append(tile) } else if let s = toTrack(k, n) { songs.append(s) }
            }
            // Songs play on through their row.
            for (i, s) in songs.enumerated() { tiles.append(Tile.of(s, songs, i)) }
            if tiles.isEmpty { return nil }
            return Shelf(title: text(header["title"]), items: tiles, moreId: more["browseId"].str.flatMap { $0.hasPrefix("FEmusic_moods_and_genres_category") ? nil : $0 }, moreParams: more["params"].str, wrap: key == "gridRenderer")
        }
    }

    private static func rows(_ list: Json, _ around: Around = Around()) -> [Track] { items(list).compactMap { toTrack($0, $1, around) } }

    // MARK: - search

    private static func searchRaw(_ query: String, _ filter: String) async throws -> Json { try await post("search", obj(["query": query, "params": filter])) }

    static func searchSongs(_ query: String) async throws -> [Track] {
        Array(try await searchRaw(query, SONGS).findAll("musicResponsiveListItemRenderer").compactMap { toTrack("musicResponsiveListItemRenderer", $0) }.prefix(30))
    }
    private static func askTiles(_ query: String, _ filter: String, _ kind: TileKind, _ most: Int) async throws -> [Tile] {
        let v = try await searchRaw(query, filter)
        return Array(v.findAll("musicResponsiveListItemRenderer").compactMap { toTile("musicResponsiveListItemRenderer", $0) }.filter { $0.kind == kind }.unique(\.id).prefix(most))
    }
    private static func searchTiles(_ query: String, _ filter: String, _ kind: TileKind, _ most: Int) async -> [Tile] { (try? await askTiles(query, filter, kind, most)) ?? [] }
    /// Everything but songs, for the search page: and what kept a part of it from coming, if something did.
    /// A bit of everything with one question: the artists, albums and playlists that fit best, the best one of all first among its kind.
    /// (Each kind on its own, with more of it, is a question of its own, and playlists are two.)
    static func searchAll(_ query: String) async throws -> [Tile] { readAll(try await post("search", obj(["query": query]))) }
    static func readAll(_ v: Json) -> [Tile] {
        var all: [Tile] = []
        // (That one stands on a card.)
        if let c = v.find("musicCardShelfRenderer") {
            let nav = c["title"]["runs"][0]["navigationEndpoint"]
            if let k = tileKind(nav), let id = browseId(nav) { all.append(Tile(kind: k, title: text(c["title"]), subtitle: about(text(c["subtitle"])), image: image(c["thumbnail"], 400), id: id)) }
        }
        all = (all + v.findAll("musicResponsiveListItemRenderer").compactMap { toTile("musicResponsiveListItemRenderer", $0) }).unique(\.id)
        return [(TileKind.artist, 6), (.album, 12), (.playlist, 12)].flatMap { k, most in all.filter { $0.kind == k }.prefix(most) }
    }
    /// All there is of one kind.
    static func search(_ query: String, _ kind: TileKind) async throws -> [Tile] {
        switch kind {
        case .artist: return try await askTiles(query, ARTISTS, kind, 12)
        case .album: return try await askTiles(query, ALBUMS, kind, 16)
        default:
            async let made = community(query)
            let own = try await askTiles(query, FEATURED, .playlist, 10)
            return (own + (await made)).unique(\.id)
        }
    }

    static func searchArtists(_ query: String) async -> [Tile] { await searchTiles(query, ARTISTS, .artist, 12) }
    static func searchAlbums(_ query: String) async -> [Tile] { await searchTiles(query, ALBUMS, .album, 16) }
    static func searchPlaylists(_ query: String) async -> [Tile] {
        async let a = searchTiles(query, FEATURED, .playlist, 10)
        async let b = community(query)
        return (await a + b).unique(\.id)
    }
    /// Playlists made by listeners.
    static func community(_ query: String) async -> [Tile] { await searchTiles(query, COMMUNITY, .playlist, 16) }

    /// The artist with this name.
    static func findArtist(_ name: String) async -> Tile? { best(await lately("artists \(name.lowercased())", { !$0.isEmpty }) { await searchArtists(name) }, name) }
    /// The same, for their page: when nothing answers, that's said, and not that there's no such artist.
    static func theArtist(_ name: String) async throws -> Tile? { best(try await lately("artists \(name.lowercased())", { !$0.isEmpty }) { try await askTiles(name, ARTISTS, .artist, 12) }, name) }
    private static func best(_ found: [Tile], _ name: String) -> Tile? { found.first { squash($0.title) == squash(name) } ?? found.first }

    /// An album title without edition tags: "(Deluxe Edition)", "[Explicit]", " - Remastered".
    private static func albumBase(_ title: String) -> String {
        var depth = 0, out = ""
        for c in title { switch c { case "(", "[": depth += 1; case ")", "]": depth = max(depth - 1, 0); default: if depth == 0 { out.append(c) } } }
        return squash(out.before(" - "))
    }

    /// The album with this title by this artist. Never one that only contains the name: "Yeezus 2" isn't "Yeezus".
    static func findAlbum(_ album: String, _ artist: String) async -> Tile? {
        let who = squash(artist)
        let found = await searchAlbums("\(artist) \(album)").filter { who.isEmpty || squash($0.subtitle).contains(who) }
        let base = albumBase(album)
        return found.first { squash($0.title) == squash(album) } ?? found.first { !base.isEmpty && albumBase($0.title) == base }
    }

    // MARK: - pages

    /// The rows of an artist's page, and nothing else.
    static func releases(_ channel: String) async throws -> [Shelf] { shelves(try await browseRaw(channel)) }

    static func artist(_ channel: String) async throws -> Page {
        let v = try await browseRaw(channel)
        let header = v["header"]["musicImmersiveHeaderRenderer"].there ?? v["header"]["musicVisualHeaderRenderer"]
        let listeners = text(header["monthlyListenerCount"]).before(" ")
        let subscribers = text(header["subscriptionButton"]["subscribeButtonRenderer"]["subscriberCountText"])
        let watch = header.at("/startRadioButton/buttonRenderer/navigationEndpoint/watchEndpoint")
        let title = text(header["title"]), story = text(header["description"])
        let views = (v.find("musicDescriptionShelfRenderer").map { text($0["subheader"]) } ?? "").before(" ")
        let shelf = v.find("musicShelfRenderer")
        let rest = shelves(v)
        let shown = Set(rest.flatMap(\.items).compactMap(\.id))
        // (That's a search, so only when there haven't been many.)
        let made = title.isEmpty || !Yt.mayLookAside() ? [] : await community(title).filter { $0.id.map { !shown.contains($0) } ?? false }
        return Page(title: title, subtitle: !listeners.isEmpty ? "\(listeners) monthly listeners" : !subscribers.isEmpty ? "\(subscribers) subscribers" : "Artist",
            image: image(v["microformat"], 544) ?? image(header["thumbnail"], 544), banner: wide(header["thumbnail"]),
            songs: shelf.map { rows($0["contents"], Around(artist: title, artistId: channel)) } ?? [], songsTitle: shelf.map { text($0["title"]) } ?? "",
            allSongsId: shelf.flatMap { $0.at("/title/runs/0/navigationEndpoint/browseEndpoint/browseId").str ?? $0.at("/bottomEndpoint/browseEndpoint/browseId").str },
            shelves: made.isEmpty ? rest : rest + [Shelf(title: "Community playlists", subtitle: "Made by listeners", items: made)], kept: Kept(id: channel), isArtist: true,
            bio: story.before("From Wikipedia (").trimmed, bioFromWikipedia: story.contains("From Wikipedia"),
            numbers: [Figure(number: listeners, what: "monthly listeners"), Figure(number: subscribers, what: "subscribers"), Figure(number: views, what: "views")].filter { !$0.number.isEmpty },
            radio: watch.isNull ? nil : RadioSeed(video: watch["videoId"].str, list: watch["playlistId"].str))
    }

    private static func pageHeader(_ v: Json) -> Json { v.find("musicResponsiveHeaderRenderer") ?? v.find("musicDetailHeaderRenderer") ?? .none }
    private static func headerWords(_ header: Json) -> String {
        let d = text(header["description"]["musicDescriptionShelfRenderer"]["description"]).some ?? text(header["description"])
        return d.count > 400 ? String(d.prefix(400)).trimmed + "…" : d
    }

    /// The uploads in a list that are music videos.
    static func filmed(_ list: Json) -> Set<String> {
        Set(list.list.compactMap { row -> String? in
            let kinds = row.findAll("musicVideoType").compactMap(\.str)
            return kinds.isEmpty || kinds.contains("MUSIC_VIDEO_TYPE_ATV") ? nil : row.find("playlistItemData")?["videoId"].str
        })
    }
    /// An album as a playlist, where every song is the one that's on the album.
    private static func albumList(_ header: Json) -> String? {
        header["buttons"].list.lazy.compactMap { $0["musicPlayButtonRenderer"].find("playlistId")?.str }.first { $0.hasPrefix("OLAK") }
    }
    /// A song that has a music video stands on its album's page as that video, and a video often sounds different: quieter, or like from the next
    /// room. Says which upload is the song itself, for each of those videos.
    static func unfilmed(_ songs: [Track], _ films: Set<String>, _ real: [Track]) -> [String: String] {
        var out: [String: String] = [:]
        for (i, s) in songs.enumerated() {
            guard let v = s.youtubeId, films.contains(v) else { continue }
            func same(_ r: Track) -> Bool { squash(r.title) == squash(s.title) }
            // (Usually it's the one at the same place.)
            out[v] = (real[safe: i].flatMap { same($0) ? $0 : nil } ?? real.first(where: same))?.youtubeId
        }
        return out
    }

    static func album(_ id: String) async throws -> Page {
        let v = try await browseRaw(id)
        let header = pageHeader(v)
        let by = text(header["straplineTextOne"]), title = text(header["title"]), cover = image(header["thumbnail"], 544)
        let around = Around(artist: by, artistId: firstId(header["straplineTextOne"]["runs"].list), album: title, albumId: id, cover: image(header["thumbnail"], 300))
        let list: Json = v.find("musicShelfRenderer")?["contents"] ?? .none, films = filmed(list)
        var songs = rows(list, around)
        if title.isEmpty, songs.isEmpty { throw other("YouTube Music doesn't have that album") }
        if !films.isEmpty, let own = albumList(header), let real = try? await browseRaw("VL\(own)"), let shelf = (real.find("musicPlaylistShelfRenderer") ?? real.find("musicShelfRenderer"))?["contents"] {
            let others = filmed(shelf), same = unfilmed(songs, films, rows(shelf).filter { s in s.youtubeId.map { !others.contains($0) } ?? false })
            songs = songs.map { s in s.youtubeId.flatMap { same[$0] }.map { s.with(youtubeId: $0) } ?? s }
            Yt.unfilm(same)
        }
        return Page(title: title, subtitle: by, about: headerWords(header), image: cover, year: text(header["subtitle"]).cut(" • ").first { isYear($0.trimmed) }?.trimmed ?? "", songs: songs, shelves: shelves(v),
            kept: Kept(id: id, name: title, owner: by, image: cover, kind: .musicAlbum))
    }

    /// A playlist, all of its songs (up to `most`). `part` is told what's there after each page, so the first songs show at once.
    static func playlist(_ id: String, _ most: Int, part: ((Page) -> Void)? = nil) async throws -> Page {
        let vl = id.hasPrefix("VL") ? id : "VL\(id)"
        let v = try await browseRaw(vl)
        let header = pageHeader(v)
        // (YouTube's own ones say "Playlist • 2026", without a name.)
        let owner = text(header["straplineTextOne"]).some ?? text(header["subtitle"]).cut(" • ").dropFirst().first { !isYear($0.trimmed) } ?? "YouTube Music"
        let title = text(header["title"])
        let shelf = v.find("musicPlaylistShelfRenderer") ?? v.find("musicShelfRenderer") ?? .none
        func next(_ list: Json) -> String? { list.list.last?.at("/continuationItemRenderer/continuationEndpoint/continuationCommand/token").str }
        var songs = rows(shelf["contents"])
        let cover = image(header["thumbnail"], 544)
        func page() -> Page { Page(title: title, subtitle: owner, about: headerWords(header), image: cover, songs: songs, kept: Kept(id: vl, name: title, owner: owner, image: cover, kind: .musicPlaylist)) }
        var token = next(shelf["contents"]) ?? shelf.at("/continuations/0/nextContinuationData/continuation").str
        while let now = token, songs.count < most {
            part?(page())
            let more = try await post("browse", obj(["continuation": now]))
            let list = more.at("/onResponseReceivedActions/0/appendContinuationItemsAction/continuationItems").there ?? more.at("/continuationContents/musicPlaylistShelfContinuation/contents")
            let found = rows(list)
            if found.isEmpty { break }
            songs += found
            token = next(list) ?? more.at("/continuationContents/musicPlaylistShelfContinuation/continuations/0/nextContinuationData/continuation").str
        }
        if title.isEmpty, songs.isEmpty { throw other("that playlist is empty or private") }
        return page()
    }

    /// Any page made of rows (a mood, new releases, all of an artist's albums).
    static func browse(_ id: String, _ params: String? = nil) async throws -> Page {
        let v = try await browseRaw(id, params)
        return Page(title: v.find("musicHeaderRenderer").map { text($0["title"]) } ?? "", shelves: shelves(v))
    }
    static func moods() async throws -> [Tile] { try await browse("FEmusic_moods_and_genres").shelves.flatMap(\.items).filter { $0.kind == .category }.unique(\.title) }

    /// The forty artists played most in a country right now, the first one the most.
    static func topArtists(_ country: String) async throws -> [Tile] {
        shelves(try await post("browse", obj(["browseId": "FEmusic_charts", "formData": obj(["selectedValues": [country.uppercased()]])]))).flatMap(\.items).filter { $0.kind == .artist }.unique(\.id)
    }

    /// Songs like this one (or an artist's mix), as YouTube Music's own "Up next" builds it.
    static func radio(_ video: String?, _ list: String?, _ most: Int) async throws -> [Track] {
        var body = obj(["playlistId": list ?? "RDAMVM\(video ?? "")", "params": "wAEB"])
        if let video { body = body.with(obj(["videoId": video])) }
        var v = try await post("next", body)
        var out: [Track] = [], had = Set<String>()
        for _ in 0..<3 {
            for s in v.findAll("playlistPanelVideoRenderer").compactMap(panelTrack) where had.insert(s.youtubeId!).inserted { out.append(s) }
            guard let token = (v.find("nextRadioContinuationData") ?? v.find("nextContinuationData"))?["continuation"].str, out.count < most else { break }
            v = try await post("next", obj(["continuation": token]))
        }
        return Array(out.prefix(most))
    }

    private static func panelTrack(_ n: Json) -> Track? {
        guard let id = n["videoId"].str else { return nil }
        var t = Track(title: text(n["title"]), duration: duration(text(n["lengthText"])) ?? 0, image: image(n, 300), youtubeId: id)
        for seg in segments(n["longBylineText"]["runs"]) {
            let kind = seg.map { pageType($0["navigationEndpoint"]) }.first { !$0.isEmpty } ?? ""
            let words = joined(seg)
            if kind == ALBUM { t = t.with(album: words, albumId: firstId(seg)) }
            else if t.artist.isEmpty, kind == ARTIST || kind.isEmpty && !isYear(words) && !isCount(words) { t = t.with(artist: words, artistId: firstId(seg), artists: credits(seg)) }
        }
        return t.artist.isEmpty ? t.with(artist: text(n["shortBylineText"])) : t
    }
}
