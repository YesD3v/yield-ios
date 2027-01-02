// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// Home, built from what you play with public pages only.
///
/// Taste: each artist gets a score from your plays (a full listen counts, a quick skip counts against), likes and library, with older plays
/// fading out. Neighbourhood: short random walks with restarts from your top artists over "Fans also like" (Pixie, Eksombatchai et al.,
/// WWW 2018); an artist reached from several of yours counts more. Songs: each artist's most popular ones, weighted by how close the artist
/// is. The walks are seeded by the date, so it changes once a day.
///
/// Artists come from Spotify's public pages where a song has its id, and from YouTube Music's where it doesn't.
struct Home: Hashable, Sendable {
    /// The day it was made, counted from 1970.
    var day = 0
    var shelves: [Shelf] = []
    /// This year's releases by artists close to yours, for Explore.
    var fresh: [Tile] = []
    /// The artists closest to yours that you don't play yet.
    var similar: [String] = []

    var isToday: Bool { day == Store.today }
    /// Every mix's songs: what "My Mix" plays.
    var myMix: [Track] { shelves.flatMap(\.items).filter { $0.kind == .mix }.flatMap(\.tracks).unique(\.key) }
    var json: Json { obj(["day": day, "sections": shelves, "fresh": fresh, "similar": similar]) }

    /// Home's rows, for Settings: (the name it's hidden by, what's in it).
    static let ROWS = [("Your Mixes", "Discover Mix and your Daily Mixes"), ("Songs you might like", "New songs, one by one"),
        ("More mixes for you", "On Repeat, Rewind and a mix for each of your top artists"), ("New from artists you follow", "Their albums and singles, as they come out"),
        ("New releases for you", "From artists you listen to"), ("Your top artists", "Who you play most"), ("Artists you might like", "Who fans of your favourites listen to"),
        ("Recently played", "Your last songs")]

    /// `quick`: from your own artists' pages only, for when there's nothing to show yet.
    static func build(_ heard: [Listen], _ liked: [Track], _ library: [Track], _ rules: Taste, seed: UInt64, quick: Bool = false) async throws -> Home { try await Builder(heard, liked, library, rules, seed, quick).build() }

    /// How much you listen to each artist: the same score Home is built from.
    static func scores(_ heard: [Listen], _ liked: [Track], _ library: [Track], _ rules: Taste) -> [String: Double] { Dictionary(Known(heard, liked, library, rules).artists.values.map { ($0.name, $0.points) }, uniquingKeysWith: { max($0, $1) }) }
}
extension Home { init(_ j: Json) { self.init(day: j["day"].int ?? 0, shelves: j["sections"].list.map { Shelf($0) }, fresh: j["fresh"].list.map { Tile($0) }, similar: j["similar"].strings) } }

// MARK: - artists, from public pages

private struct ArtistRef: Hashable, Sendable {
    var id: String, name: String, image: String?
    var json: Json { obj(["Id": id, "Name": name, "ImageUrl": image]) }
    init(_ id: String, _ name: String, _ image: String?) { self.id = id; self.name = name; self.image = image }
    init(_ j: Json) { self.init(j["Id"].str ?? "", j["Name"].str ?? "", j["ImageUrl"].str) }
}
private struct Release: Hashable, Sendable {
    var id: String, name: String, type: String, year: Int, image: String?
    var json: Json { obj(["Id": id, "Name": name, "Type": type, "Year": year, "ImageUrl": image]) }
}
private final class ArtistPage: Sendable {
    let id: String, name: String, image: String?, listeners: Int64, top: [Track], related: [ArtistRef], releases: [Release], fetched: String
    init(_ id: String, _ name: String, _ image: String?, _ listeners: Int64, _ top: [Track], _ related: [ArtistRef], _ releases: [Release], _ fetched: String) {
        self.id = id; self.name = name; self.image = image; self.listeners = listeners; self.top = top; self.related = related; self.releases = releases; self.fetched = fetched
    }
    convenience init(_ j: Json) {
        self.init(j["Id"].str ?? "", j["Name"].str ?? "", j["ImageUrl"].str, j["MonthlyListeners"].long ?? 0, Track.list(j["TopTracks"]), j["Related"].list.map { ArtistRef($0) },
            j["Releases"].list.map { Release(id: $0["Id"].str ?? "", name: $0["Name"].str ?? "", type: $0["Type"].str ?? "", year: $0["Year"].int ?? 0, image: $0["ImageUrl"].str) }, j["FetchedUtc"].str ?? "")
    }
    var json: Json { obj(["Id": id, "Name": name, "ImageUrl": image, "MonthlyListeners": listeners, "TopTracks": top, "Related": Json.array(related.map(\.json)), "Releases": Json.array(releases.map(\.json)), "FetchedUtc": fetched]) }
}

func yearNow() -> Int { Calendar(identifier: .gregorian).component(.year, from: Date()) }

/// Needed for a few seconds a day: read when Home is built, and let go of right after.
private final class Artists: @unchecked Sendable {
    private let all = Guarded<[String: ArtistPage]>(Dictionary(Store.load("home-artists.json").map.map { ($0.key, ArtistPage($0.value)) }, uniquingKeysWith: { $1 }))
    private let credited = Guarded<[String: [ArtistRef]]>(Dictionary(Store.load("spotify-track-artists.json").map.map { ($0.key, $0.value.list.map { ArtistRef($0) }) }, uniquingKeysWith: { $1 }))
    /// Pages fetched before this are asked for again.
    private let fresh = Artists.ago(7)
    private static func ago(_ days: Double) -> String { String(Store.at(Date().addingTimeInterval(-days * 86_400)).prefix(10)) }

    subscript(id: String) -> ArtistPage? { all.with { $0[id] } }
    func has(_ id: String) -> Bool { self[id] != nil }

    func save() {
        let old = Artists.ago(30)
        let pages = all.value.filter { $0.value.fetched >= old }, credits = credited.value
        Store.save("home-artists.json") { .object(.init(pages.map(\.key), pages.map(\.value.json))) }
        Store.save("spotify-track-artists.json") { .object(.init(credits.map(\.key), credits.map { .array($0.value.map(\.json)) })) }
    }

    /// Gets these, a few at a time. Ones that can't be had stay as they were. `yours`: with more of their songs than an artist's page has.
    func get(_ ids: [String], yours: Bool) async {
        let want = ids.filter { (self[$0]?.fetched ?? "") < fresh }
        _ = await each(want, atOnce: 12) { id -> Bool in
            do { let p = try await id.hasPrefix("UC") ? self.fromMusic(id, yours) : self.fromSpotify(id); self.all.with { $0[id] = p }; return true } catch { Store.log("home: artist \(id): \(said(error))"); return false }
        }
    }

    func credits(_ song: String) async -> [ArtistRef] {
        if let c = credited.with({ $0[song] }) { return c }
        guard let e = try? await Links.embed("track", song) else { return [] }
        let found = e["artists"].list.compactMap { a -> ArtistRef? in guard let id = Artists.idOf(a["uri"]), let name = a["name"].str else { return nil }; return ArtistRef(id, name, nil) }
        credited.with { $0[song] = found }
        return found
    }

    /// YouTube Music's page of an artist, in the same shape.
    private func fromMusic(_ id: String, _ yours: Bool) async throws -> ArtistPage {
        let p = try await Ytm.artist(id), year = yearNow()
        var songs = p.songs
        if yours, let list = p.allSongsId, let more = try? await Ytm.playlist(list, 20) { songs = Array(more.songs.prefix(20)) }
        return ArtistPage(id, p.title, p.image, Artists.listeners(p.numbers.first?.number), songs,
            p.shelves.filter { $0.items.allSatisfy { $0.kind == .artist } }.flatMap(\.items).compactMap { i in i.id.map { ArtistRef($0, i.title, i.image) } },
            p.shelves.filter { $0.items.allSatisfy { $0.kind == .album } }.flatMap(\.items).compactMap { i in
                guard let said = i.subtitle.cut(" · ").lazy.compactMap({ Int($0.trimmed) }).first, said >= year - 1, let id = i.id else { return nil }
                return Release(id: id, name: i.title, type: i.subtitle.contains("Single") ? "SINGLE" : i.subtitle.contains("EP") ? "EP" : "ALBUM", year: said, image: i.image)
            }, Store.now())
    }

    private static func listeners(_ s: String?) -> Int64 {
        guard let s, let last = s.last, let n = Double(s.trimmingCharacters(in: CharacterSet(charactersIn: "KMB"))) else { return 0 }
        return Int64(n * (last == "K" ? 1e3 : last == "M" ? 1e6 : last == "B" ? 1e9 : 1))
    }

    private func fromSpotify(_ id: String) async throws -> ArtistPage {
        let html = try await Net.text("https://open.spotify.com/artist/\(id)", [("Accept-Language", "en")])
        let raw = html.after("id=\"initialState\"", or: "").after(">", or: "").before("</script>").trimmed
        guard let d64 = raw.hasPrefix("{") ? Data(raw.utf8) : Data(base64Encoded: raw, options: .ignoreUnknownCharacters), let json = try? Json.parse(d64) else { throw other("Spotify's artist page changed") }
        let a = json["entities"]["items"]["spotify:artist:\(id)"]
        if a.isNull { throw other("no artist on that page") }
        func items(_ v: Json) -> [Json] { v["items"].list }
        let d = a["discography"]
        let popular = items(d["topTracks"]).map { $0["track"] }.compactMap { t -> Track? in
            guard let song = Artists.idOf(t["uri"]) else { return nil }
            return Track(title: t["name"].str ?? "", artist: items(t["artists"]).compactMap { $0["profile"]["name"].str }.joined(separator: ", "), album: t["albumOfTrack"]["name"].str ?? "", spotifyId: song,
                explicit: t["contentRating"]["label"].str == "EXPLICIT", image: Artists.picture(t["albumOfTrack"]["coverArt"]["sources"]))
        }
        func first(_ v: Json) -> [Json] { items(v).map { $0["releases"]["items"][0] } }
        let releases = ([d["latest"]] + items(d["popularReleasesAlbums"]) + first(d["albums"]) + first(d["singles"])).compactMap { r in
            Artists.idOf(r["uri"]).map { Release(id: $0, name: r["name"].str ?? "", type: r["type"].str ?? "", year: r["date"]["year"].int ?? 0, image: Artists.picture(r["coverArt"]["sources"])) }
        }.unique(\.id)
        // The widget has the top ten (the page only five) and their lengths; the page has their covers.
        let all = (try? await Links.embed("artist", id))?["trackList"].list ?? []
        let top = all.isEmpty ? popular : all.compactMap { t -> Track? in
            guard let song = Artists.idOf(t["uri"]) else { return nil }
            let p = popular.first { $0.spotifyId == song } ?? Track(spotifyId: song)
            return p.with(title: t["title"].str, artist: t["subtitle"].str?.replacingOccurrences(of: "\u{a0}", with: " "), duration: (t["duration"].num ?? 0) / 1000, explicit: t["isExplicit"].bool)
        }
        return ArtistPage(id, a["profile"]["name"].str ?? "", Artists.picture(a["visuals"]["avatarImage"]["sources"]), a["stats"]["monthlyListeners"].long ?? 0, top,
            items(a["relatedContent"]["relatedArtists"]).compactMap { r in Artists.idOf(r["uri"]).map { ArtistRef($0, r["profile"]["name"].str ?? "", Artists.picture(r["visuals"]["avatarImage"]["sources"])) } }, releases, Store.now())
    }

    private static func picture(_ sources: Json) -> String? {
        let all = sources.list.compactMap { s in s["url"].str.map { (s["width"].int ?? 0, $0) } }.sorted { $0.0 < $1.0 }
        return (all.first { (250...400).contains($0.0) } ?? all.last)?.1
    }
    private static func idOf(_ uri: Json) -> String? { uri.str?.afterLast(":") }
}

// MARK: - helpers

/// Dice that fall the same way for the same seed.
struct Dice: RandomNumberGenerator {
    private var s: UInt64
    init(_ seed: UInt64) { s = seed }
    mutating func next() -> UInt64 {
        s &+= 0x9e3779b97f4a7c15
        var z = s
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }
    mutating func roll() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func jitter() -> Double { 0.85 + roll() * 0.3 }
}

/// Who's on a song, one by one. (Spotify only has commas between them: an "&" there is part of a name.)
func people(_ s: Track) -> [String] { s.spotifyId != nil ? names(s.artist, [", "]) : s.everyone.map(\.name) }
/// A song whatever its edition: "artist|title" without what's in brackets.
private func titleKey(_ title: String, _ artist: String) -> String { "\(names(artist).first ?? "")|\(cleanTitle(title))".lowercased() }
private extension Track { var nameKey: String { titleKey(title, artist) } }

func songOf(_ l: Listen) -> Track {
    let video = l.key.hasPrefix("yt:") ? String(l.key.dropFirst(3)) : nil
    return Track(title: l.title, artist: l.artist, album: video != nil ? "YouTube" : "", spotifyId: l.spotifyId, image: l.image, youtubeId: video, localPath: l.key.hasPrefix("file:") ? String(l.key.dropFirst(5)) : nil)
}

private func namesIn(_ songs: [Track]) -> String { songs.map(\.primaryArtist).unique { $0.lowercased() }.prefix(3).joined(separator: ", ") }

/// Never two songs by the same artist in a row, when that can be avoided.
func spreadOut(_ songs: [Track]) -> [Track] {
    var left = songs, out: [Track] = []
    while !left.isEmpty {
        let last = out.last?.primaryArtist.lowercased()
        out.append(left.remove(at: left.firstIndex { $0.primaryArtist.lowercased() != last } ?? 0))
    }
    return out
}

/// Songs you know and new ones in turn, so that `share` of them are new from start to finish.
private func blend(_ known: [Track], _ fresh: [Track], _ share: Double) -> [Track] {
    var i = 0, j = 0, seen = Set<String>(), out: [Track] = []
    while true {
        let left = i < known.count && share < 1, right = j < fresh.count && share > 0
        if !left, !right { return out }
        let next: Track
        if right, !left || Double(j + 1) <= share * Double(i + j + 1) + 1e-9 { next = fresh[j]; j += 1 } else { next = known[i]; i += 1 }
        if seen.insert(next.nameKey).inserted { out.append(next) }
    }
}

private func notTooMany(_ songs: [Track], _ most: Int) -> [Track] { var count: [String: Int] = [:]; return songs.filter { count[$0.primaryArtist.lowercased(), default: 0] += 1; return count[$0.primaryArtist.lowercased()]! <= most } }

/// An artist's name as the letters on a mix's cover: long names on two lines, broken near the middle.
private func coverLines(_ artist: String) -> String {
    let name = Array(artist.uppercased().replacingOccurrences(of: "|", with: ""))
    if name.count <= 7 { return String(name) }
    guard let at = name.indices.filter({ name[$0] == " " }).min(by: { abs($0 - name.count / 2) < abs($1 - name.count / 2) }) else { return String(name) }
    return String(name[..<at]) + "\n" + String(name[(at + 1)...])
}

private final class Scored { let name: String; var points = 0.0; init(_ n: String) { name = n } }

private final class Known {
    var artists: [String: Scored] = [:]
    var tracks: [String: Double] = [:]
    private var order: [String] = []
    private var byKey: [String: Track] = [:]
    var artistNames = Set<String>()
    private var titles = Set<String>()
    /// Every song you know, in the order they were met.
    var info: [Track] { order.compactMap { byKey[$0] } }

    init(_ heard: [Listen], _ liked: [Track], _ library: [Track], _ rules: Taste) {
        let life = rules.by(rules.pace, 75, 6, 21)
        // How much of each artist is skipped: a skip counts that much against them. (Nearly nothing for the one you hear all day.)
        var shares: [String: (skips: Double, all: Double)] = [:]
        func main(_ l: Listen) -> String { people(songOf(l)).first?.lowercased() ?? "" }
        for l in heard { let skip = l.fraction < 0.4 && l.seconds < 30, s = shares[main(l)] ?? (0, 0); shares[main(l)] = (s.skips + (skip ? 1 : 0), s.all + 1) }
        for l in heard {
            let signal = l.fraction >= 0.8 ? 1.0 : l.fraction >= 0.4 ? 0.5 : l.seconds < 30 ? -0.4 : 0.1
            if signal > 0 ? rules.usePlays : rules.useSkips {
                let w = signal * pow(0.5, Store.daysSince(l.at) / life)
                credit(people(songOf(l)), w < 0 ? w * 1.6 * (shares[main(l)].map { $0.skips / $0.all } ?? 1) : w)
                tracks[l.key, default: 0] += w
            }
            know(songOf(l))
        }
        for s in liked {
            if rules.useLiked { credit(people(s), 1.5); tracks[s.key, default: 0] += 1.5 }
            byKey[s.key] = nil // (the liked copy knows more about the song than a play does)
            know(s)
        }
        for s in library {
            if rules.usePlaylists { credit(people(s), 0.1) }
            know(s)
        }
        // Each song you turned down counts a little against its artist.
        for a in Not.rules.songArtists { credit([a], -0.6) }
        order = order.unique { $0 }
    }

    private func credit(_ who: [String], _ weight: Double) {
        // The main artist gets full credit, featured ones half; a skip only counts against the main one.
        for (i, a) in who.enumerated() {
            let k = a.lowercased()
            let s = artists[k] ?? Scored(a)
            artists[k] = s
            s.points += i == 0 ? weight : max(weight, 0) * 0.5
        }
    }
    private func know(_ s: Track) {
        titles.insert(s.nameKey)
        for a in people(s) { artistNames.insert(a.lowercased()) }
        if byKey[s.key] == nil { byKey[s.key] = s; order.append(s.key) }
    }
    func isNew(_ t: Track) -> Bool { byKey[t.key] == nil && !titles.contains(t.nameKey) }
    /// Songs you know by these artists, the ones you play and like most first.
    func by(_ who: Set<String>, _ rules: Taste, _ dice: inout Dice, _ most: Int) -> [Track] {
        var found: [(Double, Track)] = []
        for s in info where people(s).contains(where: { who.contains($0.lowercased()) }) && rules.allows(s) {
            let p = (tracks[s.key] ?? 0) + 0.2
            if p > 0 { found.append((p * dice.jitter(), s)) }
        }
        return found.sorted { $0.0 > $1.0 }.prefix(most).map(\.1)
    }
}

// MARK: - putting it together

private final class Builder {
    let heard: [Listen], liked: [Track], library: [Track], rules: Taste, quick: Bool, known: Known, size: Int
    var dice: Dice
    let artists = Artists()

    init(_ heard: [Listen], _ liked: [Track], _ library: [Track], _ rules: Taste, _ seed: UInt64, _ quick: Bool) {
        self.heard = heard; self.liked = liked; self.library = library; self.rules = rules; self.quick = quick
        known = Known(heard, liked, library, rules)
        dice = Dice(seed)
        size = rules.mixLength.clamped(10, 100)
    }

    private func walk(_ seeds: [ArtistRef]) -> [String: Double] {
        let weights = seeds.indices.map { 1 / Double($0 + 1).squareRoot() }
        let total = weights.reduce(0, +)
        let stop = rules.by(rules.reach, 0.62, 0.16, 0.35), near = rules.by(rules.reach, 0.6, 0.1, 0.3)
        var boosted: [String: Double] = [:]
        for (n, seed) in seeds.enumerated() {
            guard let home = artists[seed.id], !home.related.isEmpty else { continue }
            var visits: [String: Int] = [:], page = home
            for _ in 0..<Int(6000 * weights[n] / total) {
                if page.related.isEmpty || dice.roll() < stop { page = home }
                // The most similar come first: likelier next steps.
                let all = page.related
                var r = dice.roll() * all.indices.reduce(0) { $0 + 1 / (1 + near * Double($1)) }
                var next = all[all.count - 1]
                for i in all.indices { r -= 1 / (1 + near * Double(i)); if r <= 0 { next = all[i]; break } }
                visits[next.id, default: 0] += 1
                page = artists[next.id] ?? home
            }
            for (id, v) in visits { boosted[id, default: 0] += Double(v).squareRoot() }
        }
        return boosted.mapValues { $0 * $0 }
    }

    private func mix(_ title: String, _ subtitle: String, _ about: String, _ cover: String, _ songs: [Track], _ image: String?) -> Tile {
        Tile(kind: .mix, title: title, subtitle: subtitle, image: image ?? songs.lazy.compactMap(\.image).first, tracks: songs, about: about, coverText: cover)
    }

    func build() async throws -> Home {
        if rules.byStyle { await Styles.learn(known.artists.values.filter { $0.points > 0 }.sorted { $0.points > $1.points }.prefix(60).map(\.name), 60) }
        for a in known.artists.values where a.points > 0 { a.points *= rules.weight(a.name) }
        var home = Home(day: Store.today)
        if known.artists.isEmpty { return home }

        // Your top artists: their ids come from one of your songs by each.
        var seeds: [ArtistRef] = []
        let favourites = Array(known.artists.filter { $0.value.points > 0 }.sorted { $0.value.points > $1.value.points }.prefix(24))
        let info = known.info
        func place(_ s: Track, _ name: String) -> Int? { people(s).firstIndex { $0.lowercased() == name } }
        func onSpotify(_ name: String) -> String? { info.compactMap { s in s.spotifyId.flatMap { id in place(s, name).map { (min($0, 1), id) } } }.min { $0.0 < $1.0 }?.1 }
        // (All at once, so the ones below only have to be looked at.)
        _ = await each(favourites.prefix(16).compactMap { onSpotify($0.key) }.unique { $0 }, atOnce: 8) { await self.artists.credits($0).count }
        for (name, _) in favourites {
            if seeds.count >= 12 { break }
            var found: ArtistRef?
            if let id = onSpotify(name) { found = await artists.credits(id).first { $0.name.lowercased() == name } }
            if found == nil { found = info.lazy.filter { place($0, name) != nil }.compactMap { s in s.everyone.first { $0.name.lowercased() == name && $0.id?.hasPrefix("UC") == true } }.first.map { ArtistRef($0.id!, $0.name, nil) } }
            if found == nil, let t = await Ytm.findArtist(name), squash(t.title) == squash(name), let id = t.id { found = ArtistRef(id, t.title, t.image) }
            if let found, !seeds.contains(where: { $0.id == found.id }) { seeds.append(found) }
        }
        await artists.get(seeds.map(\.id), yours: true)
        seeds.removeAll { !artists.has($0.id) }
        if seeds.isEmpty { throw Trouble.down("no artist's page answered") }

        // Walk "Fans also like", looking up the most promising unknown artists in between.
        // (Fewer on YouTube Music: that's where the songs come from too, and it shouldn't be asked too much.)
        let most = Int(rules.by(rules.reach, 24, 60, 40)), budget = quick ? 0 : seeds.allSatisfy { $0.id.hasPrefix("UC") } ? most * 3 / 5 : most
        var fetched = 0, scores: [String: Double] = [:]
        for round in 0..<3 {
            scores = walk(seeds)
            let ahead = scores.filter { !artists.has($0.key) }.sorted { $0.value > $1.value }.prefix((budget - fetched) / (3 - round)).map(\.key)
            if ahead.isEmpty { break }
            fetched += ahead.count
            await artists.get(ahead, yours: false)
        }
        if fetched > 0 { scores = walk(seeds) }
        let yours = seeds.compactMap { artists[$0.id] }
        if rules.byStyle { await Styles.learn(Array(scores.sorted { $0.value > $1.value }.compactMap { artists[$0.key]?.name }.prefix(70)), 70) }
        let own_ = Set(seeds.map(\.id))
        let near = scores.filter { !own_.contains($0.key) }.compactMap { id, p -> (Double, ArtistPage)? in
            guard let page = artists[id], !known.artistNames.contains(page.name.lowercased()) else { return nil }
            let points = p * rules.fame(page.listeners) * pow(rules.weight(page.name), 2)
            return points > 0 ? (points, page) : nil
        }.sorted { $0.0 > $1.0 }

        // ---- Your Mixes: a discovery mix, then Daily Mixes around your top artists
        let best = near.first?.0 ?? 1
        var finds: [(Double, Track)] = []
        for (score, page) in near.prefix(max(size * 2 / rules.perNewArtist, 40)) {
            let likely = page.top.filter(known.isNew).enumerated().map { (rules.popularity($0.offset), $0.element) }.filter { rules.allows($0.1) }.sorted { $0.0 > $1.0 }.prefix(rules.perNewArtist)
            for (l, s) in likely { finds.append((score / best * l * dice.jitter(), s)) }
        }
        let discover = spreadOut(Array(finds.sorted { $0.0 > $1.0 }.map(\.1).unique(\.nameKey).prefix(size)))
        var mixes: [Tile] = []
        if !discover.isEmpty { mixes.append(mix("Discover Mix", tf("New to you: {0}", namesIn(discover)), t("Songs you haven't played by artists that fans of your favourites listen to. New picks every day."), "DISCOVER", discover, nil)) }
        // Artists that list each other as similar share a mix.
        var groups: [[ArtistPage]] = []
        for p in yours {
            func like(_ a: ArtistPage, _ b: ArtistPage) -> Bool { a.related.contains { $0.id == b.id } }
            if let g = groups.firstIndex(where: { $0.contains { like($0, p) || like(p, $0) } }) { groups[g].append(p) } else if groups.count < 5 { groups.append([p]) }
        }
        var number = 1
        for group in groups {
            let own = known.by(Set(group.map { $0.name.lowercased() }), rules, &dice, size)
            // Their popular songs, then their closest neighbours'.
            var new: [(Double, Track)] = []
            for p in group { for (r, t) in p.top.enumerated() { new.append((rules.popularity(r) * 2, t)) } }
            for p in group.flatMap({ $0.related.prefix(size / 5) }).unique(\.id).compactMap({ artists[$0.id] }) {
                let close = 1 + log(1 + (scores[p.id] ?? 0)), w = rules.weight(p.name)
                new += p.top.enumerated().map { (rules.popularity($0.offset) * close / 10 * w, $0.element) }.sorted { $0.0 > $1.0 }.prefix(3)
            }
            let fresh = Array(new.filter { known.isNew($0.1) }.map { ($0.0 * dice.jitter(), $0.1) }.sorted { $0.0 > $1.0 }.map(\.1).filter(rules.allows).prefix(size))
            let songs = Array(notTooMany(blend(own, fresh, rules.share), rules.perArtist(size)).prefix(size))
            if songs.count < 8 { continue }
            let featured = (group.map(\.name) + group.flatMap { $0.related.prefix(2) }.map(\.name)).filter { rules.weight($0) > 0 }.unique { $0.lowercased() }.prefix(3)
            mixes.append(mix("Daily Mix \(number)", tf("{0} and more", featured.joined(separator: ", ")), tf("{0}, with songs you love and some you haven't heard yet.", group.map(\.name).joined(separator: ", ")), "MIX|\(number)", spreadOut(songs), group[0].image))
            number += 1
        }
        func tiles(_ songs: [Track]) -> [Tile] { songs.enumerated().map { Tile.of($0.element, songs, $0.offset) } }
        var shelves: [Shelf] = []
        func row(_ title: String, _ subtitle: String, _ items: [Tile]) { if !items.isEmpty { shelves.append(Shelf(title: title, subtitle: subtitle, items: items)) } }

        // ---- More mixes: what you can't stop playing, what you haven't played in a while, one per top artist
        let mineByKey = Dictionary((liked + library).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        func from(_ l: Listen) -> Track { mineByKey[l.key] ?? songOf(l) }
        let recent = heard.filter { Store.daysSince($0.at) <= 30 }
        var more: [Tile] = []
        if rules.usePlays {
            var order: [String] = [], often: [String: [Listen]] = [:]
            for l in recent where l.fraction >= 0.5 || l.seconds >= 90 { if often[l.key] == nil { order.append(l.key) }; often[l.key, default: []].append(l) }
            let again = order.map { often[$0]! }.filter { $0.count >= 2 }.enumerated().sorted { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }.map { from($0.element[0]) }
            let rep = Array(again.filter(rules.allows).unique(\.nameKey).prefix(size))
            if rep.count >= 8 { more.append(mix("On Repeat", namesIn(rep), t("The songs you've played the most this past month, your number one first."), "ON\nREPEAT", rep, nil)) }
        }
        let lately = Set(recent.map { titleKey($0.title, $0.artist) })
        let old = rules.usePlays ? heard.filter { $0.fraction >= 0.8 && Store.daysSince($0.at) > 30 }.map(from) : []
        let rewind = Array(notTooMany(((rules.useLiked ? liked : []) + old).filter { !lately.contains($0.nameKey) && rules.allows($0) }.unique(\.nameKey).shuffled(using: &dice), rules.perArtist(size)).prefix(size))
        if rewind.count >= 8 { let r = spreadOut(rewind); more.append(mix("Rewind", namesIn(r), t("Songs you love that you haven't played in over a month."), "REWIND", r, nil)) }
        // A mix named after an artist has a little more that's new in it than a Daily Mix.
        let share = rules.share > 0 && rules.share < 1 ? min(rules.share + 0.15, 1) : rules.share
        for page in yours.prefix(6) {
            let mine = known.by([page.name.lowercased()], rules, &dice, size).map { mineByKey[$0.key] ?? $0 }
            let popular = page.top.filter { known.isNew($0) && rules.allows($0) }
            var like: [(Double, Track)] = []
            for p in page.related.prefix(max(size / 3, 8)).compactMap({ artists[$0.id] }) {
                let w = rules.weight(p.name)
                var some: [(Double, Track)] = []
                for (r, t) in p.top.enumerated() where known.isNew(t) { let v = rules.popularity(r) * dice.jitter() * w; if v > 0, rules.allows(t) { some.append((v, t)) } }
                like += some.sorted { $0.0 > $1.0 }.prefix(2)
            }
            let similar = like.sorted { $0.0 > $1.0 }.map(\.1)
            // Two of theirs, then three like them, and so on.
            var new: [Track] = [], a = 0, b = 0
            while a < popular.count || b < similar.count {
                for _ in 0..<2 where a < popular.count { new.append(popular[a]); a += 1 }
                for _ in 0..<3 where b < similar.count { new.append(similar[b]); b += 1 }
            }
            let songs = Array(blend(mine, new, share).prefix(size))
            if songs.count < 8 { continue }
            let others = page.related.filter { rules.weight($0.name) > 0 }.prefix(2).map(\.name).joined(separator: ", ")
            more.append(mix("\(page.name) Mix", others.isEmpty ? t("Their songs, and some like them") : tf("With {0} and more", others),
                tf("{0}: the songs you know, the ones you might not, and artists their fans listen to.", page.name), coverLines(page.name), spreadOut(songs), page.image))
        }

        // Every mix gets its cover: its own picture first, a song's when another mix already has that one.
        var shown = Set<String>()
        func covered(_ group: [Tile]) async -> [Tile] {
            var used: [Double] = [], out: [Tile] = []
            for var m in group {
                var found: (String, Double)?
                for u in ([m.image].compactMap { $0 } + m.tracks.compactMap(\.image)).unique({ $0 }).filter({ !shown.contains($0) }).prefix(5) { if let h = await Covers.hueOf(u) { found = (u, h); break } }
                let hue = Covers.pickHue(found?.1, &used)
                if let found { shown.insert(found.0) }
                m.image = "dots:\(Int(hue.rounded()))|\(found?.0 ?? "")"
                out.append(m)
            }
            return out
        }
        row("Your Mixes", "Built from what you play, new every day", await covered(mixes))
        row("Songs you might like", "Based on the artists you listen to", tiles(Array(discover.prefix(16))))
        row("More mixes for you", "Made by Yield around your favourites", await covered(more))

        // ---- New releases from your artists (this year and last): albums before singles, two from each
        let year = yearNow()
        func release(_ r: Release, _ by: String) -> Tile {
            Tile(kind: r.id.hasPrefix("MPRE") ? .album : .spotAlbum, title: r.name, subtitle: "\(r.type == "SINGLE" ? "Single" : r.type == "EP" ? "EP" : "Album") · \(by) · \(r.year)", image: r.image, id: r.id, by: by)
        }
        var seen = Set<String>(), out: [(Int, Int, Tile)] = []
        for (rank, p) in yours.enumerated() {
            for r in p.releases.filter({ $0.year >= year - 1 && seen.insert($0.id).inserted }).enumerated().sorted(by: { (-$0.element.year, $0.element.type == "SINGLE" ? 1 : 0, $0.offset) < (-$1.element.year, $1.element.type == "SINGLE" ? 1 : 0, $1.offset) }).prefix(2) { out.append((-r.element.year, rank, release(r.element, p.name))) }
        }
        row("New releases for you", "From artists you listen to", out.enumerated().sorted { ($0.element.0, $0.element.1, $0.offset) < ($1.element.0, $1.element.1, $1.offset) }.prefix(16).map(\.element.2))
        func face(_ p: ArtistPage, _ sub: String) -> Tile { Tile(kind: p.id.hasPrefix("UC") ? .artist : .spotArtist, title: p.name, subtitle: sub, image: p.image, id: p.id) }
        row("Your top artists", "", yours.map { face($0, t("Artist")) })
        row("Artists you might like", "Fans of your favourites listen to them", near.prefix(20).map { _, p in face(p, yours.first { $0.related.contains { $0.id == p.id } }.map { tf("Fans of {0} like them", $0.name) } ?? t("Suggested for you")) })
        row("Recently played", "", tiles(heard.filter { $0.seconds >= 20 }.unique(\.key).prefix(20).map(from)))
        artists.save()

        // Tiles you turned down stay off Home (what you played recently is history, so it stays).
        home.shelves = shelves.map { s in if s.title == "Recently played" { return s }; var n = s; n.items = s.items.filter { !Not.rules.tile($0) }; return n }.filter { !$0.items.isEmpty }
        home.fresh = Array(near.prefix(50).compactMap { _, p in p.releases.filter { $0.year == year }.min { ["ALBUM": 0, "EP": 1][$0.type] ?? 2 < ["ALBUM": 0, "EP": 1][$1.type] ?? 2 }.map { release($0, p.name) } }.filter { !Not.rules.tile($0) }.prefix(24))
        home.similar = near.prefix(80).map(\.1.name)
        return home
    }
}
