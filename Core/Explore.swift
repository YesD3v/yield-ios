// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// An album in the spotlight.
struct Spot: Hashable, Sendable { var tile: Tile; var kind: String; var out: String; var style: String }

/// A list of what's hot.
struct Hot: Hashable, Sendable, Identifiable { let id: String, name: String, playlist: String, style: String }

/// A day, without a time: days since 1970 and what the calendar says about them.
enum Day {
    private static let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    static func number(_ iso: String) -> Int? {
        let p = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let d = utc.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return nil }
        return Int((d.timeIntervalSince1970 / 86_400).rounded(.down))
    }
    static func parts(_ n: Int) -> (year: Int, month: Int, day: Int) { let c = utc.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(n) * 86_400 + 43_200)); return (c.year!, c.month!, c.day!) }
}

/// Explore: an album you may like in the spotlight, what's hot with a list per type of music, and rows that go on sideways. The charts are
/// the same for everyone; what's put first goes by what you play.
enum Explore {
    /// An album on Apple Music's chart: what it's called, who made it, its cover and its date (days since 1970).
    struct ChartAlbum: Hashable, Sendable {
        var title: String, artist: String, kind: String, style: String?, released: Int?, art: String?, place: Int
        var json: Json { obj(["title": title, "artist": artist, "kind": kind, "style": style, "released": released, "art": art, "place": place]) }
        func tile(_ size: Int, _ date: Bool) -> Tile {
            // ".../100x100bb.jpg" says how big.
            let image = art.flatMap { $0.contains("/") ? "\($0.beforeLast("/"))/\(size)x\(size)bb.\($0.afterLast("."))" : nil }
            var line = artist
            if date, let released { let d = Day.parts(released); line = "\(artist) · \(tf("{0} {1}", t(String(MONTHS[d.month - 1].prefix(3))), d.day))" }
            return Tile(kind: .named, title: title, subtitle: line, image: image, by: artist)
        }
        static func read(_ j: Json) -> ChartAlbum { ChartAlbum(title: j["title"].str ?? "", artist: j["artist"].str ?? "", kind: j["kind"].str ?? "Album", style: j["style"].str, released: j["released"].int, art: j["art"].str, place: j["place"].int ?? 0) }
    }

    /// What Explore was last made from, kept on disk so it's there at once the next time.
    struct Charts: Sendable {
        var built = 0, country = ""
        var albums: [ChartAlbum] = [], artists: [Tile] = [], moods: [Tile] = []
        var isEmpty: Bool { albums.isEmpty && artists.isEmpty && moods.isEmpty }
        var json: Json { obj(["built": built, "country": country, "albums": Json.array(albums.map(\.json)), "artists": artists, "moods": moods]) }
        static func read(_ j: Json) -> Charts { Charts(built: j["built"].int ?? 0, country: j["country"].str ?? "", albums: j["albums"].list.map(ChartAlbum.read), artists: j["artists"].list.map { Tile($0) }, moods: j["moods"].list.map { Tile($0) }) }
    }

    struct Shown: Sendable { var spots: [Spot] = []; var rows: [Shelf] = []; var lists: [Hot] = LISTS }

    static let LISTS = [("hits", "Hits", "37i9dQZF1DXcBWIGoYBM5M", ""), ("new", "New this week", "37i9dQZF1DX4JAvHpjipBk", ""), ("hiphop", "Hip-hop", "37i9dQZF1DX0XUsuxWHRQd", "Hip-hop"), ("pop", "Pop", "37i9dQZF1DWUa8ZRTfalHk", "Pop"),
        ("rnb", "R&B", "37i9dQZF1DX4SBhb3fqCJd", "R&B and soul"), ("rock", "Rock", "37i9dQZF1DXcF6B6QPhFDv", "Rock"), ("alternative", "Alternative", "37i9dQZF1DX82GYcclJ3Ug", "Alternative"), ("dance", "Dance", "37i9dQZF1DX4dyzvuaRJ0n", "Dance"),
        ("latin", "Latin", "37i9dQZF1DX10zKzsJ2jva", "Latin"), ("country", "Country", "37i9dQZF1DX1lVhptIYRda", "Country"), ("afrobeats", "Afrobeats", "37i9dQZF1DWYkaDif7Ztbp", "Afrobeats"), ("kpop", "K-pop", "37i9dQZF1DX9tPFwDMOaN1", "K-pop"),
        ("metal", "Metal", "37i9dQZF1DWTcqUzwhNmKv", "Metal"), ("dancehall", "Dancehall", "37i9dQZF1DXan38dNVDdl4", "Reggae"), ("punjabi", "Punjabi", "37i9dQZF1DX5cZuAHLNjGz", "Indian"), ("global", "Global 50", "37i9dQZEVXbMDoHDwVN2tF", "")]
        .map { Hot(id: $0.0, name: $0.1, playlist: $0.2, style: $0.3) }

    /// The countries Settings offers, besides the phone's own.
    static let COUNTRIES = [("us", "the United States"), ("gb", "the United Kingdom"), ("ca", "Canada"), ("au", "Australia"), ("fr", "France"), ("de", "Germany"), ("es", "Spain"), ("it", "Italy"), ("nl", "the Netherlands"), ("be", "Belgium"),
        ("ch", "Switzerland"), ("se", "Sweden"), ("no", "Norway"), ("dk", "Denmark"), ("pl", "Poland"), ("pt", "Portugal"), ("br", "Brazil"), ("mx", "Mexico"), ("ar", "Argentina"), ("co", "Colombia"), ("jp", "Japan"), ("kr", "South Korea"),
        ("in", "India"), ("ng", "Nigeria"), ("za", "South Africa"), ("tr", "Türkiye")]
    static func country(_ chosen: String) -> String { chosen.count == 2 ? chosen.lowercased() : (Locale.current.region?.identifier.lowercased()).flatMap { $0.count == 2 ? $0 : nil } ?? "us" }
    static func countryName(_ code: String) -> String { COUNTRIES.first { $0.0 == code }?.1 ?? Locale(identifier: "en").localizedString(forRegionCode: code) ?? code }

    static let MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    private static let NOISE = ["lullab", "white noise", "brown noise", "pink noise", "green noise", "rain sound", "sleep", "meditation", "relaxing", "study music", "calm baby", "sounds of nature"]
    /// Played all night by people asleep, not listened to.
    private static func isNoise(_ s: String) -> Bool { let l = s.lowercased(); return NOISE.contains { l.contains($0) } }

    /// The hundred most played albums in a country, the most played first.
    private static func albums(_ country: String) async throws -> [ChartAlbum] {
        var out: [ChartAlbum] = []
        for a in try await Net.json("https://rss.applemarketingtools.com/api/v2/\(country)/music/most-played/100/albums.json").at("/feed/results").list {
            guard var title = a["name"].str?.trimmed.some, let artist = a["artistName"].str?.trimmed.some, !isNoise(title), !isNoise(artist) else { continue }
            let kind = title.hasSuffix(" - Single") ? "Single" : title.hasSuffix(" - EP") ? "EP" : "Album"
            title = title.without(suffix: " - Single").without(suffix: " - EP")
            let style = a["genres"].list.filter { $0["genreId"].str != "34" }.lazy.compactMap { g in g["genreId"].str.flatMap(Styles.byNumber) ?? g["name"].str.flatMap(Styles.match) }.first
            out.append(ChartAlbum(title: title, artist: artist, kind: kind, style: style, released: a["releaseDate"].str.flatMap(Day.number), art: a["artworkUrl100"].str, place: out.count + 1))
        }
        return out
    }

    private static func came(_ released: Int?) -> String {
        guard let r = released else { return "" }
        let d = Day.parts(r), n = Store.today - r
        if n < 0 { return t("Out soon") }
        if n == 0 { return t("Out today") }
        if n == 1 { return t("Out yesterday") }
        if n < 14 { return tf("Out {0} days ago", n) }
        if n < 75 { return tf("Out {0} weeks ago", n / 7) }
        return d.year == Day.parts(Store.today).year ? tf("Out in {0}", t(MONTHS[d.month - 1])) : tf("From {0}", d.year)
    }

    /// The charts of a country. What couldn't be had stays as it was in `old`.
    static func fetch(_ country: String, _ old: Charts?) async -> Charts {
        async let a = (try? await albums(country)) ?? []
        async let b = (try? await Ytm.topArtists(country)) ?? []
        async let c = (try? await Ytm.moods()) ?? []
        let (albums, artists, moods) = await (a, b, c)
        let whole = !albums.isEmpty && !artists.isEmpty && !moods.isEmpty
        return Charts(built: whole ? Store.seconds : 0, country: country, albums: albums.isEmpty && old?.country == country ? old!.albums : albums, artists: artists.isEmpty ? old?.artists ?? [] : artists, moods: moods.isEmpty ? old?.moods ?? [] : moods)
    }

    /// Puts it in order: how much of what's played is of which type of music, as far as the charts know the artists.
    static func arrange(_ all: Charts, _ heard: [Listen], _ home: Home) -> Shown {
        let not = Not.rules
        let albums = all.albums.filter { !not.style($0.style) && !not.tile($0.tile(100, false)) }
        var plays: [String: Double] = [:]
        for l in heard.prefix(600) { for a in l.artist.split(separator: ",") { plays[String(a).trimmed.lowercased(), default: 0] += l.fraction } }
        func by(_ s: String) -> [String] { s.split(whereSeparator: { $0 == "," || $0 == "&" }).map { String($0).trimmed.lowercased() } }
        var shares: [String: Double] = [:]
        for a in albums { if let s = a.style { shares[s, default: 0] += by(a.artist).reduce(0) { $0 + (plays[$1] ?? 0) } } }
        let total = max(shares.values.reduce(0, +), 0.001)
        shares = shares.mapValues { $0 / total }
        let similar = Set(home.similar.map { $0.lowercased() })
        func share(_ s: String?) -> Double { s.flatMap { shares[$0] } ?? 0 }
        func age(_ a: ChartAlbum) -> Int { a.released.map { max(Store.today - $0, 0) } ?? 9999 }
        func fit(_ a: ChartAlbum) -> Double {
            let who = by(a.artist)
            var f = 0.2 + 2.4 * share(a.style)
            f += who.contains { plays[$0] != nil } ? 1.1 : who.contains { similar.contains($0) } ? 0.7 : 0
            f += 0.7 * (1 - Double(a.place) / 100)
            return f + (age(a) <= 14 ? 0.35 : age(a) <= 45 ? 0.15 : 0)
        }
        let best = albums.filter { $0.kind != "Single" }.map { (fit($0), $0) }.sorted { ($0.0, -$0.1.place) > ($1.0, -$1.1.place) }.map(\.1)
        let recent = best.filter { age($0) <= 75 }
        let front = Array((recent.count >= 3 ? recent : best).prefix(6))
        let place = t(countryName(all.country))
        var rows: [Shelf] = []
        func row(_ title: String, _ subtitle: String, _ items: [Tile], double: Bool = false) { if items.count >= 3 { rows.append(Shelf(title: title, subtitle: subtitle, items: items, double: double)) } }
        row("New albums", "Out lately, the ones that fit you first", recent.filter { a in !front.contains { $0.place == a.place } }.map { $0.tile(300, true) })
        row("From artists like yours", "This year's releases by artists you don't play yet", home.fresh.filter { !not.tile($0) })
        row("Top albums", tf("Most played in {0} right now", place), albums.map { $0.tile(300, false) })
        row("Top artists", tf("Most played in {0} right now", place), all.artists.filter { !not.tile($0) })
        row("Moods & genres", "", all.moods.filter { !not.tile($0) }, double: true)
        func rank(_ h: Hot) -> Int { h.id == "hits" ? 0 : h.id == "new" ? 1 : h.style.isEmpty ? 3 : 2 }
        let lists = LISTS.enumerated().sorted { (rank($0.element), -share($0.element.style), $0.offset) < (rank($1.element), -share($1.element.style), $1.offset) }.map(\.element)
        return Shown(spots: front.map { Spot(tile: $0.tile(600, false), kind: t($0.kind), out: came($0.released), style: $0.style.map { t($0) } ?? "") }, rows: rows, lists: lists)
    }
}

/// An artist whose page is looked at now and then: what wasn't there before is news.
struct Followed: Hashable, Sendable, Identifiable {
    var id: String, name: String, image: String?
    /// You follow them; otherwise they're watched because you play them a lot.
    var chosen: Bool
    /// What they had out already.
    var seen: Set<String> = []
    var checked = ""
    var json: Json { obj(["Id": id, "Name": name, "ImageUrl": image, "IsChosen": chosen, "Seen": Array(seen), "CheckedUtc": checked]) }
    static func read(_ j: Json) -> Followed { Followed(id: j["Id"].str ?? "", name: j["Name"].str ?? "", image: j["ImageUrl"].str, chosen: j["IsChosen"].bool ?? false, seen: Set(j["Seen"].strings), checked: j["CheckedUtc"].str ?? "") }
}
/// Something new by one of them.
struct News: Hashable, Sendable, Identifiable {
    var id: String, title: String, kind: String, artist: String, artistId: String, image: String?, found: String
    var json: Json { obj(["Id": id, "Title": title, "Kind": kind, "Artist": artist, "ArtistId": artistId, "ImageUrl": image, "FoundUtc": found]) }
    static func read(_ j: Json) -> News { News(id: j["Id"].str ?? "", title: j["Title"].str ?? "", kind: j["Kind"].str ?? "Album", artist: j["Artist"].str ?? "", artistId: j["ArtistId"].str ?? "", image: j["ImageUrl"].str, found: j["FoundUtc"].str ?? "") }
    var tile: Tile { Tile(kind: .album, title: title, subtitle: "\(artist) · \(t(kind))", image: image, id: id, by: artist) }

    /// What's new on an artist's page since the last look. The first look only remembers.
    static func compare(_ a: Followed, _ shelves: [Shelf], _ now: String) -> (Followed, [News]) {
        let p = now.prefix(10).split(separator: "-").compactMap { Int($0) }, year = p.first ?? yearNow(), month = p.count > 1 ? p[1] : 6
        var next = a, out: [News] = []
        for i in shelves.filter({ $0.title.contains("Album") || $0.title.contains("Single") }).flatMap(\.items) {
            guard i.kind == .album, let id = i.id else { continue }
            let title = "t:\(squash(i.title))"
            let known = next.seen.contains(id) || next.seen.contains(title)
            next.seen.formUnion([id, title])
            // An old record that's only new to the page isn't news.
            let lately = i.subtitle.contains("\(year)") || month <= 2 && i.subtitle.contains("\(year - 1)")
            if known || a.seen.isEmpty || !lately { continue }
            out.append(News(id: id, title: i.title, kind: i.subtitle.contains("Single") ? "Single" : i.subtitle.contains("EP") ? "EP" : "Album", artist: a.name, artistId: a.id, image: i.image, found: now))
        }
        next.checked = now
        return (next, out)
    }
}
