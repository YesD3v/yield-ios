// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// Where something in the library is from.
enum Service: Int, CaseIterable, Sendable {
    case spotify, apple, youTube, amazon, soundCloud, deezer
    var name: String { ["Spotify", "Apple Music", "YouTube Music", "Amazon Music", "SoundCloud", "Deezer"][rawValue] }
    var color: UInt32 { [0x1ED760, 0xFA3C55, 0xFF3B3B, 0x25D1DA, 0xFF6A22, 0xA74BFF][rawValue] }
    static func of(_ k: Kind) -> Service {
        switch k {
        case .playlist, .album: return .spotify
        case .youTubePlaylist, .musicAlbum, .musicPlaylist: return .youTube
        case .applePlaylist, .appleAlbum: return .apple
        case .soundCloudPlaylist: return .soundCloud
        case .deezerPlaylist, .deezerAlbum: return .deezer
        case .amazonPlaylist, .amazonAlbum: return .amazon
        }
    }
}

/// An address of a playlist, an album, a song or an artist.
enum WebLink: Hashable, Sendable {
    case spotify(kind: String, id: String)
    case playlist(String), album(String), channel(String), video(String)
    case deezer(kind: String, id: String)
    /// On music.apple.com; a song on an album's page has its number as well.
    case apple(kind: String, url: String, song: String)
    case amazon(kind: String, url: String)
    case soundCloud(kind: String, url: String)
    /// A share link that leads to one of the others.
    case short(String)

    var service: Service {
        switch self {
        case .spotify: return .spotify
        case .playlist, .album, .channel, .video: return .youTube
        case .deezer: return .deezer
        case .apple: return .apple
        case .amazon: return .amazon
        case .soundCloud: return .soundCloud
        case .short(let u): return u.contains("spotify") ? .spotify : u.contains("soundcloud") ? .soundCloud : .deezer
        }
    }
    var describe: String {
        switch self {
        case .spotify(let k, _): return k == "playlist" ? "Spotify playlist" : k == "album" ? "Spotify album" : "Spotify song"
        case .playlist: return "YouTube Music playlist"
        case .album: return "YouTube Music album"
        case .channel: return "YouTube Music artist"
        case .video: return "YouTube Music song"
        case .amazon(let k, _): return k == "playlist" ? "Amazon Music playlist. Amazon shows visitors its first 50 songs, so up to 50 come in." : k == "album" ? "Amazon Music album" : "Amazon Music song"
        case .deezer: return "Deezer link"
        case .apple(let k, _, _): return k == "playlist" ? "Apple Music playlist. Apple shows visitors its first 50 songs, so up to 50 come in." : k == "album" ? "Apple Music album" : "Apple Music song"
        case .soundCloud(let k, _): return k == "playlist" ? "SoundCloud playlist. SoundCloud only shows visitors its first few songs, so those come in." : "SoundCloud song"
        case .short: return "Share link"
        }
    }
}

/// Public playlists, albums and songs from Spotify, Apple Music, YouTube Music, Amazon Music, SoundCloud and Deezer, without any account.
/// Spotify's embed page gives the first 100 songs; the token it hands every visitor reads the rest (an undocumented door: if it closes, the
/// first 100 stay).
enum Links {
    typealias Progress = (Int, Int) -> Void
    private static let ADDRESS = Pattern("(https?://\\S+|spotify:\\S+)")
    private static func ok(_ s: String) -> Bool { s.count >= 8 && s.utf8.allSatisfy { (97...122).contains($0) || (65...90).contains($0) || (48...57).contains($0) } }

    static func parse(_ said: String) -> WebLink? {
        // (Share menus put words around the address.)
        let text = ADDRESS.first(said)?.first ?? said.trimmed
        if text.hasPrefix("spotify:") { let p = text.cut(":"); return p.count == 3 && ["playlist", "album", "track"].contains(p[1]) ? .spotify(kind: p[1], id: p[2]) : nil }
        let rest = text.without(prefix: "https://").without(prefix: "http://")
        guard rest.contains("/") else { return nil }
        let host = rest.before("/").lowercased(), path = rest.after("/").before("?").before("#"), query = rest.after("?", or: "").before("#")
        func arg(_ name: String) -> String? { query.cut("&").first { $0.hasPrefix("\(name)=") }.flatMap { Net.unescape($0.after("=")).some } }
        let parts = path.cut("/").filter { !$0.isEmpty && !$0.hasPrefix("intl-") && $0 != "embed" }
        let plain = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if ["spotify.link", "link.deezer.com", "deezer.page.link", "on.soundcloud.com"].contains(host) { return .short(text) }
        if host.hasSuffix("spotify.com") { return parts.count >= 2 && ["playlist", "album", "track"].contains(parts[0]) ? .spotify(kind: parts[0], id: parts[1]) : nil }
        if host.hasSuffix("deezer.com") {
            guard let at = parts.firstIndex(where: { ["playlist", "album", "track"].contains($0) }), at + 1 < parts.count else { return nil }
            return .deezer(kind: parts[at], id: parts[at + 1])
        }
        if ["music.apple.com", "geo.music.apple.com", "itunes.apple.com"].contains(host) {
            // /us/playlist/name/pl.xxx, /us/album/name/123 (?i=456 for one song), /us/song/name/456
            let r = parts.first?.count == 2 ? Array(parts.dropFirst()) : parts
            guard r.count >= 2, let last = r.last else { return nil }
            let url = "https://music.apple.com/\(plain)"
            if r[0] == "playlist", last.hasPrefix("pl.") { return .apple(kind: "playlist", url: url, song: "") }
            if r[0] == "album", last.isDigits { return arg("i").map { .apple(kind: "song", url: url, song: $0) } ?? .apple(kind: "album", url: url, song: "") }
            if r[0] == "song", last.isDigits { return .apple(kind: "song", url: url, song: last) }
            return nil
        }
        if host.hasSuffix("soundcloud.com") {
            let url = "https://soundcloud.com/\(plain)"
            if parts.count == 3, parts[1] == "sets" { return .soundCloud(kind: "playlist", url: url) }
            if parts.count == 2, !["discover", "search", "you", "charts", "stream"].contains(parts[0]), !["sets", "tracks", "albums", "likes", "reposts", "popular-tracks", "followers", "following"].contains(parts[1]) { return .soundCloud(kind: "song", url: url) }
            return nil
        }
        if market(host) != nil {
            guard let id = parts[safe: 1], ok(id) else { return nil }
            let song = arg("trackAsin").flatMap { ok($0) ? $0 : nil }
            switch parts[0] {
            case "albums": return song.map { .amazon(kind: "song", url: "https://\(host)/tracks/\($0)") } ?? .amazon(kind: "album", url: "https://\(host)/albums/\(id)")
            case "tracks": return .amazon(kind: "song", url: "https://\(host)/tracks/\(id)")
            case "playlists", "user-playlists": return .amazon(kind: "playlist", url: "https://\(host)/\(parts[0])/\(id)")
            default: return nil
            }
        }
        if host == "music.youtube.com" {
            switch parts.first {
            case "watch": return arg("v").map { .video($0) }
            case "playlist": return arg("list").map { .playlist($0) }
            case "channel": return parts[safe: 1].map { .channel($0) }
            case "browse": return parts[safe: 1].map { $0.hasPrefix("MPRE") ? .album($0) : $0.hasPrefix("UC") ? .channel($0) : .playlist($0) }
            default: return nil
            }
        }
        return nil
    }

    /// What a link leads to, as a page. `progress` hears how many songs are in, of how many.
    static func open(_ link: WebLink, _ progress: @escaping Progress = { _, _ in }) async throws -> Page {
        switch link {
        case .spotify(let k, let id): return try await spotify(k, id, progress)
        case .playlist(let id): return try await Ytm.playlist(id, 5000)
        case .album(let id): return try await Ytm.album(id)
        case .channel(let id): return try await Ytm.artist(id)
        case .video(let id): return one(try await Yt.video(id))
        case .deezer(let k, let id): return try await deezer(k, id)
        case .apple(let k, let url, let song): return try await apple(k, url, song)
        case .amazon(let k, let url): return try await amazon(k, url)
        case .soundCloud(let k, let url): return try await soundcloud(k, url)
        case .short(let url):
            let (at, status, page) = try await Net.follow(url)
            if let l = landed(at, page) { return try await open(l, progress) }
            if status >= 400 && status != 404 { throw Trouble.status(status) }
            throw other("that share link doesn't lead to a playlist, album or song")
        }
    }

    /// Where a share link leads: `at` is the address it ends up at, `page` what's there.
    static func landed(_ at: String, _ page: String) -> WebLink? {
        func real(_ text: String) -> WebLink? { if let l = parse(text) { if case .short = l { return nil }; return l }; return nil }
        if let l = real(at) { return l }
        // (It's an artist or so. What else is on that page isn't what was shared.)
        if at.hasPrefix("https://www.deezer.com/") || at.hasPrefix("https://soundcloud.com/") { return nil }
        // Spotify's stays where it is, and its page says where to go.
        var rest = page[...]
        while let r = rest.range(of: "https://") {
            let u = String(rest[r.lowerBound...].prefix { !"\"'<&\\ ".contains($0) })
            if ["https://open.spotify.com/", "https://www.deezer.com/", "https://soundcloud.com/"].contains(where: { u.hasPrefix($0) }), let l = real(u) { return l }
            rest = rest[r.upperBound...]
        }
        return nil
    }

    // MARK: - Spotify

    private static let token = Guarded<String?>(nil)

    static func embed(_ kind: String, _ id: String) async throws -> Json {
        let html = try await Net.text("https://open.spotify.com/embed/\(kind)/\(id)")
        let state = data(html, "<script id=\"__NEXT_DATA__\" type=\"application/json\">", "</script>").at("/props/pageProps/state")
        if let t = state.at("/settings/session/accessToken").str { token.value = t }
        guard let e = state.at("/data/entity").there else { throw other("Couldn't read that Spotify \(kind). Is it public?") }
        return e
    }

    private static func picture(_ e: Json) -> String? {
        let all = (e["coverArt"]["sources"].list + e["visualIdentity"]["image"].list).compactMap { p in p["url"].str.map { (p["maxWidth"].int ?? p["width"].int ?? 0, $0) } }.sorted { $0.0 < $1.0 }
        return (all.first { (200...700).contains($0.0) } ?? all.last)?.1
    }
    private static func isTrack(_ t: Json) -> Bool { t["entityType"].str.map { $0 == "track" } ?? true }
    private static func spotifyTrack(_ t: Json, _ album: String, _ image: String?) -> Track {
        Track(title: t["title"].str ?? "", artist: (t["subtitle"].str ?? "").replacingOccurrences(of: "\u{a0}", with: " "), album: album, duration: (t["duration"].num ?? 0) / 1000, spotifyId: t["uri"].str?.afterLast(":"), explicit: t["isExplicit"].bool, image: image)
    }

    /// The first songs of a playlist (up to a hundred), from its embed page alone.
    static func embedSongs(_ id: String) async throws -> [Track] { try await embed("playlist", id)["trackList"].list.filter(isTrack).map { spotifyTrack($0, "", nil) } }

    private static func spotify(_ kind: String, _ id: String, _ progress: @escaping Progress) async throws -> Page {
        let e = try await embed(kind, id)
        let name = e["name"].str ?? e["title"].str ?? "", image = picture(e)
        if kind == "track" { return one(Track(title: name, artist: e["artists"].list.compactMap { $0["name"].str }.joined(separator: ", "), duration: (e["duration"].num ?? 0) / 1000, spotifyId: id, explicit: e["isExplicit"].bool, image: image)) }
        let album = kind == "album"
        var songs = e["trackList"].list.filter(isTrack).map { spotifyTrack($0, album ? name : "", album ? image : nil) }
        // Undocumented: without it, the first 100 stay.
        if !album { do { songs += try await rest(id, songs, progress) } catch { Store.log("spotify: only the first \(songs.count) songs: \(said(error))") } }
        return list(id, name, e["subtitle"].str ?? "", image, album ? .album : .playlist, songs)
    }

    private static func backend(_ url: String) async throws -> Json {
        for wait in [0, 2, 4, 8] {
            try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000_000)
            guard let t = token.value else { throw other("no token") }
            do { return try await Net.json(url, [("Authorization", "Bearer \(t)"), ("Accept", "application/json")]) } catch Trouble.status(429) {}
        }
        throw Trouble.status(429)
    }

    /// The songs of a long playlist past the ones that are here.
    private static func rest(_ id: String, _ have: [Track], _ progress: @escaping Progress) async throws -> [Track] {
        if have.count < 95 { return [] }
        var uris: [String] = []
        while true {
            let v = try await backend("https://spclient.wg.spotify.com/playlist/v2/playlist/\(id)?from=\(uris.count)&length=500")
            let items = v.at("/contents/items").list
            uris += items.compactMap { $0["uri"].str }
            if items.isEmpty || v.at("/contents/truncated").bool != true { break }
        }
        let here = Set(have.compactMap(\.spotifyId))
        let missing = uris.filter { $0.hasPrefix("spotify:track:") }.map { $0.without(prefix: "spotify:track:") }.filter { !here.contains($0) }
        var out: [Track] = []
        for part in missing.chunks(48) {
            out += await each(part, atOnce: 8) { try? await details($0) }.compactMap { $0 }
            progress(have.count + out.count, have.count + missing.count)
        }
        return out
    }

    /// Spotify's ids are base 62; its backend wants the number in hex.
    static func hexId(_ id: String) -> String {
        var n = [UInt64](repeating: 0, count: 4) // 32 bits each, the smallest first
        for c in id.utf8 {
            var carry: UInt64
            switch c { case 48...57: carry = UInt64(c - 48); case 97...122: carry = UInt64(c - 97 + 10); default: carry = UInt64(c) &- 65 &+ 36 }
            for i in n.indices { let v = n[i] * 62 + carry; n[i] = v & 0xFFFF_FFFF; carry = v >> 32 }
        }
        return n.reversed().map { String(format: "%08llx", $0) }.joined()
    }

    private static func details(_ id: String) async throws -> Track {
        let v = try await backend("https://spclient.wg.spotify.com/metadata/4/track/\(hexId(id))?market=from_token")
        let covers = v.at("/album/cover_group/image").list
        return Track(title: v["name"].str ?? "", artist: v["artist"].list.compactMap { $0["name"].str }.joined(separator: ", "), album: v["album"]["name"].str ?? "", duration: (v["duration"].num ?? 0) / 1000, spotifyId: id,
            explicit: v["explicit"].bool == true, image: (covers.first { $0["size"].str == "DEFAULT" } ?? covers.first)?["file_id"].str.map { "https://i.scdn.co/image/\($0)" })
    }

    // MARK: - covers of Spotify's songs

    private static let covers = Guarded<[String: String]>(Dictionary(Store.load("covers.json").map.compactMap { k, v in v.str.map { (k, $0) } }, uniquingKeysWith: { $1 }))

    /// A song's cover: its own, or the one found for it.
    static func cover(_ t: Track) -> String? { t.image ?? t.spotifyId.flatMap { id in covers.with { $0[id] } } }

    /// The ones that were found, for another device; and what another one found already.
    static var found: [String: String] { covers.value }
    static func learn(_ j: Json) {
        covers.with { for (k, v) in j.map where $0[k] == nil { if let u = v.str, u.hasPrefix("https://") { $0[k] = u } } }
        Store.save("covers.json") { covers.value.json }
    }

    static func findCover(_ id: String) async throws -> String? {
        if let u = covers.with({ $0[id] }) { return u }
        guard let u = try await Net.json("https://open.spotify.com/oembed?url=https://open.spotify.com/track/\(id)")["thumbnail_url"].str else { return nil }
        covers.with { $0[id] = u }
        Store.save("covers.json") { covers.value.json }
        return u
    }

    // MARK: - Apple Music and SoundCloud (their web pages' own data)

    /// What stands between two pieces of a page.
    private static func between(_ html: String, _ from: String, _ to: String) -> String? {
        guard let a = html.range(of: from), let b = html.range(of: to, range: a.upperBound..<html.endIndex) else { return nil }
        return String(html[a.upperBound..<b.lowerBound])
    }
    private static func data(_ html: String, _ from: String, _ to: String) -> Json { between(html, from, to).flatMap { try? Json.parse($0) } ?? .none }

    static func unescapeHtml(_ s: String) -> String {
        [("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&#x3D;", "="), ("&#x60;", "`"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&amp;", "&")].reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
    private static func appleArt(_ v: Json, _ size: Int) -> String? { v.at("/dictionary/url").str.map { $0.replacingOccurrences(of: "{w}", with: "\(size)").replacingOccurrences(of: "{h}", with: "\(size)").replacingOccurrences(of: "{f}", with: "jpg") } }

    private static func apple(_ kind: String, _ url: String, _ song: String) async throws -> Page {
        let html = try await Net.text(url)
        if kind == "song", !url.contains("/album/") {
            let v = data(html, "<script id=schema:song type=\"application/ld+json\">", "</script>")
            guard let name = v["name"].str else { throw other("Couldn't read that Apple Music song.") }
            let by = v["audio"]["byArtist"][0]["name"].str ?? v["audio"]["byArtist"]["name"].str ?? ""
            return one(Track(title: unescapeHtml(name), artist: unescapeHtml(by), album: unescapeHtml(v["audio"]["inAlbum"]["name"].str ?? ""), duration: isoSpan(v["timeRequired"].str ?? ""), image: v["image"].str?.replacingOccurrences(of: "1200x630bb", with: "300x300bb")))
        }
        let sections = data(html, "<script type=\"application/json\" id=\"serialized-server-data\">", "</script>").at("/data/0/data/sections")
        if sections.isNull { throw other("Couldn't read that Apple Music page. Is it public?") }
        let header = sections.list.first { $0["itemKind"].str == "containerDetailHeaderLockup" }?["items"][0] ?? .none
        let items = sections.list.filter { $0["itemKind"].str == "trackLockup" }.flatMap { $0["items"].list }
        let name = header["title"].str ?? "Apple Music", onAlbum = url.contains("/album/")
        func read(_ t: Json) -> Track {
            Track(title: t["title"].str ?? "", artist: t["artistName"].str ?? t.at("/subtitleLinks/0/title").str ?? "", album: t.at("/tertiaryLinks/0/title").str ?? (onAlbum ? name : ""), duration: (t["duration"].num ?? 0) / 1000,
                  explicit: t["showExplicitBadge"].bool, image: appleArt(t["artwork"], 300) ?? (onAlbum ? appleArt(header["artwork"], 300) : nil))
        }
        if kind == "song" {
            guard let it = items.first(where: { let id = $0.at("/contentDescriptor/identifiers/storeAdamID"); return (id.str ?? id.long.map { "\($0)" }) == song }) else { throw other("Couldn't find that song on its Apple Music album.") }
            return one(read(it))
        }
        return list(url, name, header.at("/subtitleLinks/0/title").str ?? "Apple Music", appleArt(header["artwork"], 600), onAlbum ? .appleAlbum : .applePlaylist, items.filter { $0["isDisabled"].bool != true }.map(read))
    }

    private static func soundcloud(_ kind: String, _ url: String) async throws -> Page {
        let v = data(try await Net.text(url), "window.__sc_hydration = ", ";</script>")
        guard let d = v.list.first(where: { $0["hydratable"].str == (kind == "song" ? "sound" : "playlist") })?["data"].there else { throw other("Couldn't read that SoundCloud page. Is it public?") }
        func art(_ v: Json) -> String? { v.str?.replacingOccurrences(of: "-large.", with: "-t500x500.") }
        func read(_ t: Json) -> Track {
            // The artist the uploader named, if any; otherwise whoever uploaded it.
            Track(title: t["title"].str ?? "", artist: t.at("/publisher_metadata/artist").str?.some ?? t.at("/user/username").str ?? "", album: t.at("/publisher_metadata/album_title").str ?? "",
                  duration: (t["full_duration"].num ?? t["duration"].num ?? 0) / 1000, image: art(t["artwork_url"]) ?? art(t["user"]["avatar_url"]))
        }
        if kind == "song" { return one(read(d)) }
        // The page has the details of the first few songs only; the rest are bare numbers.
        let songs = d["tracks"].list.filter { $0["title"].str != nil }.map(read)
        return list(url, d["title"].str ?? "SoundCloud", d.at("/user/username").str ?? "SoundCloud", art(d["artwork_url"]) ?? songs.first?.image, .soundCloudPlaylist, songs)
    }

    /// Amazon Music's shops: the end of the address, the shop's number and its country.
    private static let shops = ["com": ("ATVPDKIKX0DER", "US"), "ca": ("A2EUQ1WTGCTBG2", "CA"), "co.uk": ("A1F83G8C2ARO7P", "GB"), "de": ("A1PA6795UKMFR9", "DE"), "fr": ("A13V1IB3VIYZZH", "FR"), "it": ("APJ6JRA9NG5V4", "IT"),
        "es": ("A1RKKUPIHCS9HS", "ES"), "co.jp": ("A1VC38T7YXB528", "JP"), "com.au": ("A39IBJ37TRP1C6", "AU"), "com.br": ("A2Q3Y263D00KWC", "BR"), "com.mx": ("A1AM78C64UM0Y8", "MX"), "in": ("A21TJRUUN4KGV", "IN")]
    private static func market(_ host: String) -> (String, String)? { host.hasPrefix("music.amazon.") ? shops[host.without(prefix: "music.amazon.")] : nil }

    /// Amazon Music's player for other websites: it lists what's on a playlist or an album, for anyone.
    private static func amazon(_ kind: String, _ url: String) async throws -> Page {
        let host = url.without(prefix: "https://").before("/")
        let (shop, country) = market(host) ?? ("ATVPDKIKX0DER", "US")
        guard let p = readAmazon(try await Net.text("https://\(host)/embed/\(url.afterLast("/"))/?marketplaceId=\(shop)&musicTerritory=\(country)"), kind, url) else { throw other("Couldn't read that Amazon Music page. Is it public, and from your country's Amazon?") }
        return p
    }

    private static func readAmazon(_ html: String, _ kind: String, _ url: String) -> Page? {
        func tidy(_ s: String) -> String { unescapeHtml(s).words.joined(separator: " ") }
        // What a link in a piece of the page says: the text between its tags.
        func said(_ part: String, _ from: String) -> String? { part.range(of: from).flatMap { between(String(part[$0.lowerBound...]), ">", "</a>") }.map(tidy) }
        // ".../I/61Ul._SY96_.jpg": the size is part of the name.
        func art(_ u: String, _ size: Int) -> String { u.contains("._") && !u.contains("%7C") ? "\(u.beforeLast("._"))._SY\(size)_.jpg" : u }
        guard let h = html.range(of: "class=\"headerDetails\"") else { return nil }
        let head = String(html[h.lowerBound...])
        guard let name = said(head, "id=\"contentTitle\"") else { return nil }
        let image = html.range(of: "headerImg").flatMap { between(String(html[$0.lowerBound...]), "<img src=\"", "\"") }.map { art(tidy($0), 600) }
        let by = between(head, "class=\"headerMetaData grey truncate\">", "class=\"invertedControls\"").flatMap { said($0, "<a ") } ?? ""
        let songs = html.cut("<li class=\"trackItem").dropFirst().compactMap { part -> Track? in
            func link(_ from: String) -> String? { part.range(of: from).flatMap { said(String(part[$0.lowerBound...]), "<a ") } }
            guard let title = link("trackListTitle") else { return nil }
            return Track(title: title.without(suffix: "[Explicit]").trimmed, artist: link("trackListArtist")?.some ?? by, album: kind == "album" ? name : "", explicit: title.hasSuffix("[Explicit]"),
                         image: between(part, "background-image: url('", "'").map { art(tidy($0), 300) } ?? (kind != "playlist" ? image : nil))
        }
        if songs.isEmpty { return kind == "song" ? one(Track(title: name.without(suffix: "[Explicit]").trimmed, artist: by, explicit: name.hasSuffix("[Explicit]"), image: image)) : nil }
        if kind == "song" { return one(songs[0]) }
        return list(url, name, by.some ?? "Amazon Music", image, kind == "album" ? .amazonAlbum : .amazonPlaylist, songs)
    }

    /// "PT3M25S" in seconds.
    static func isoSpan(_ s: String) -> Double {
        var all = 0.0, n = ""
        for c in s.without(prefix: "PT") {
            switch c { case "H": all += (Double(n) ?? 0) * 3600; n = ""; case "M": all += (Double(n) ?? 0) * 60; n = ""; case "S": all += Double(n) ?? 0; n = ""; default: n.append(c) }
        }
        return all
    }

    /// A single song, as a page.
    private static func one(_ t: Track) -> Page { Page(title: t.title, subtitle: t.artist, image: t.image, songs: [t]) }
    private static func list(_ id: String, _ name: String, _ owner: String, _ image: String?, _ kind: Kind, _ songs: [Track]) -> Page {
        Page(title: name, subtitle: owner, image: image, songs: songs, kept: Kept(id: id, name: name, owner: owner, image: image, kind: kind))
    }

    // MARK: - Deezer

    private static func deezer(_ kind: String, _ id: String) async throws -> Page {
        let v = try await Net.json("https://api.deezer.com/\(kind)/\(id)")
        if !v["error"].isNull { throw other("Deezer doesn't show that one. Is it public?") }
        let name = v["title"].str ?? ""
        func cover(_ v: Json) -> String? { v["cover_big"].str ?? v["picture_big"].str }
        func read(_ t: Json) -> Track {
            Track(title: t["title"].str ?? "", artist: t["artist"]["name"].str ?? "", album: kind == "album" ? name : t["album"]["title"].str ?? "", duration: t["duration"].num ?? 0, explicit: t["explicit_lyrics"].bool, image: cover(t["album"]) ?? cover(v))
        }
        if kind == "track" { return one(read(v)) }
        var songs = v.at("/tracks/data").list.map(read)
        let total = v["nb_tracks"].int ?? 0
        while songs.count < total {
            let found = try await Net.json("https://api.deezer.com/\(kind)/\(id)/tracks?index=\(songs.count)&limit=100")["data"].list.map(read)
            if found.isEmpty { break }
            songs += found
        }
        return list("deezer:\(id)", name, (kind == "album" ? v["artist"]["name"].str : v["creator"]["name"].str) ?? "", cover(v), kind == "album" ? .deezerAlbum : .deezerPlaylist, songs)
    }

    /// The address a kept list has on the web.
    static func address(_ c: Kept) -> String? {
        switch c.kind {
        case .playlist: return c.id.contains(":") ? nil : "https://open.spotify.com/playlist/\(c.id)" // (what someone likes there has no address)
        case .album: return "https://open.spotify.com/album/\(c.id)"
        case .youTubePlaylist: return "https://www.youtube.com/playlist?list=\(c.id)"
        case .musicAlbum: return "https://music.youtube.com/browse/\(c.id)"
        case .musicPlaylist: return "https://music.youtube.com/playlist?list=\(c.id.without(prefix: "VL"))"
        case .deezerPlaylist, .deezerAlbum: return "https://www.deezer.com/\(c.kind.isAlbum ? "album" : "playlist")/\(c.id.without(prefix: "deezer:"))"
        default: return c.id.hasPrefix("http") ? c.id : nil
        }
    }

    /// The link a kept list came from.
    static func of(_ c: Kept) -> WebLink {
        let what = c.kind.isAlbum ? "album" : "playlist"
        switch c.kind {
        case .playlist, .album: return .spotify(kind: what, id: c.id)
        case .youTubePlaylist, .musicPlaylist: return .playlist(c.id)
        case .musicAlbum: return .album(c.id)
        case .deezerPlaylist, .deezerAlbum: return .deezer(kind: what, id: c.id.without(prefix: "deezer:"))
        case .applePlaylist, .appleAlbum: return .apple(kind: what, url: c.id, song: "")
        case .soundCloudPlaylist: return .soundCloud(kind: "playlist", url: c.id)
        case .amazonPlaylist, .amazonAlbum: return .amazon(kind: what, url: c.id)
        }
    }

    /// Where a song is on the web, for sharing.
    static func address(_ t: Track) -> String {
        if let id = t.spotifyId { return "https://open.spotify.com/track/\(id)" }
        if let id = t.youtubeId ?? Yt.known(t) { return "https://music.youtube.com/watch?v=\(id)" }
        return "https://music.youtube.com/search?q=\(Net.escape("\(t.artist) \(t.title)"))"
    }
}
