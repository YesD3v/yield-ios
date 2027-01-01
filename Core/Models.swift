// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// One of a song's artists.
struct Credit: Hashable, Sendable { var name: String; var id: String? }

/// A song. The saved shapes are the ones every Yield uses, so a library can be carried over.
final class Track: Hashable, Sendable, Identifiable {
    let title: String
    let artist: String
    let album: String
    /// In seconds; 0 when it isn't known.
    let duration: Double
    let spotifyId: String?
    /// nil when unknown.
    let explicit: Bool?
    let image: String?
    let youtubeId: String?
    /// A song from your own files.
    let localPath: String?
    let artistId: String?
    let albumId: String?
    /// Everyone on it, where the service says so by name; otherwise empty, and `everyone` reads them out of `artist`.
    let artists: [Credit]
    /// "496M plays", in lists of an artist's songs.
    let plays: String
    /// Who a song is, the same across playlists.
    let key: String

    init(title: String = "", artist: String = "", album: String = "", duration: Double = 0, spotifyId: String? = nil, explicit: Bool? = nil, image: String? = nil, youtubeId: String? = nil,
         localPath: String? = nil, artistId: String? = nil, albumId: String? = nil, artists: [Credit] = [], plays: String = "") {
        self.title = title; self.artist = artist; self.album = album; self.duration = duration; self.spotifyId = spotifyId; self.explicit = explicit; self.image = image; self.youtubeId = youtubeId
        self.localPath = localPath; self.artistId = artistId; self.albumId = albumId; self.artists = artists; self.plays = plays
        if let localPath { key = "file:\(localPath.lowercased())" }
        else if let spotifyId { key = "sp:\(spotifyId)" }
        else if let youtubeId, album == "YouTube" { key = "yt:\(youtubeId)" }
        else { key = "\(artist)|\(title)".lowercased() }
    }

    /// The same song with something about it changed.
    func with(title: String? = nil, artist: String? = nil, album: String? = nil, duration: Double? = nil, explicit: Bool? = nil, image: String? = nil, youtubeId: String? = nil, artistId: String? = nil,
              albumId: String? = nil, artists: [Credit]? = nil) -> Track {
        Track(title: title ?? self.title, artist: artist ?? self.artist, album: album ?? self.album, duration: duration ?? self.duration, spotifyId: spotifyId, explicit: explicit ?? self.explicit,
              image: image ?? self.image, youtubeId: youtubeId ?? self.youtubeId, localPath: localPath, artistId: artistId ?? self.artistId, albumId: albumId ?? self.albumId, artists: artists ?? self.artists, plays: plays)
    }

    var id: String { key }
    var everyone: [Credit] { artists.isEmpty ? names(artist).enumerated().map { Credit(name: $1, id: $0 == 0 ? artistId : nil) } : artists }
    var primaryArtist: String { artist.before(",").trimmed }
    var durationText: String { duration > 0 ? clock(duration) : "" }

    static func == (a: Track, b: Track) -> Bool {
        a === b || a.key == b.key && a.title == b.title && a.artist == b.artist && a.album == b.album && a.image == b.image && a.duration == b.duration && a.youtubeId == b.youtubeId && a.explicit == b.explicit
    }
    func hash(into h: inout Hasher) { h.combine(key) }

    var json: Json {
        let j = obj(["Title": title, "Artist": artist, "Album": album, "Duration": span(duration), "SpotifyId": spotifyId, "IsExplicit": explicit, "ImageUrl": image, "YouTubeId": youtubeId,
                     "LocalPath": localPath, "ArtistId": artistId, "AlbumId": albumId])
        return artists.isEmpty ? j : j.with(obj(["Artists": Json.array(artists.map { obj(["Name": $0.name, "Id": $0.id]) })]))
    }
    convenience init(_ j: Json) {
        self.init(title: j["Title"].str ?? "", artist: j["Artist"].str ?? "", album: j["Album"].str ?? "", duration: span(j["Duration"].str), spotifyId: j["SpotifyId"].str, explicit: j["IsExplicit"].bool,
                  image: j["ImageUrl"].str, youtubeId: j["YouTubeId"].str, localPath: j["LocalPath"].str, artistId: j["ArtistId"].str, albumId: j["AlbumId"].str,
                  artists: j["Artists"].list.map { Credit(name: $0["Name"].str ?? "", id: $0["Id"].str) })
    }
    static func list(_ j: Json) -> [Track] { j.list.map { Track($0) } }
}
extension Track: JsonOut {}

/// Names with a comma or an "&" in them that are one artist.
private let ONE = [
    "tyler, the creator", "earth, wind & fire", "simon & garfunkel", "hall & oates", "daryl hall & john oates", "mumford & sons", "above & beyond", "chase & status",
    "crosby, stills, nash & young", "crosby, stills & nash", "emerson, lake & palmer", "blood, sweat & tears", "peter, paul & mary", "iron & wine", "angus & julia stone",
    "macklemore & ryan lewis", "now, now", "belle & sebastian", "she & him", "sam & dave", "coheed & cambria", "brooks & dunn",
]

/// "A, B & C feat. D" as its names. `marks`: what may be between them.
func names(_ line: String, _ marks: [String] = [", ", " & ", " feat. ", " ft. "]) -> [String] {
    var out: [String] = []
    var rest = Array(line.trimmed)
    func find(_ m: [Character], in low: [Character], from: Int) -> Int? {
        guard low.count >= m.count, from <= low.count - m.count else { return nil }
        return (from...(low.count - m.count)).first { i in (0..<m.count).allSatisfy { low[i + $0] == m[$0] } }
    }
    while !rest.isEmpty {
        let low = Array(String(rest).lowercased())
        var from = 0
        if low.count == rest.count {
            let text = String(low)
            if let act = ONE.first(where: { text.hasPrefix($0) && !(low.count > $0.count && (low[$0.count].isLetter || low[$0.count].isNumber)) }) { from = act.count }
        }
        var cut: (at: Int, long: Int)?
        for m in marks {
            let chars = Array(m)
            var at = find(chars, in: low, from: from)
            while m == " & ", let a = at {
                let next = String(low[(a + 3)...])
                guard next.hasPrefix("the ") || next.hasPrefix("his ") || next.hasPrefix("her ") else { break }
                at = find(chars, in: low, from: a + 1)
            }
            if let a = at, cut == nil || a < cut!.at { cut = (a, chars.count) }
        }
        var name = String(cut.map { Array(rest[..<$0.at]) } ?? rest).trimmed
        while name.hasSuffix(",") { name.removeLast() }
        if !name.isEmpty, !out.contains(where: { $0.lowercased() == name.lowercased() }) { out.append(name) }
        rest = cut.map { Array(String(rest[($0.at + $0.long)...]).trimmed) } ?? []
    }
    return out
}

/// Where a saved playlist or album is from. Stored by number.
enum Kind: Int, Sendable {
    case playlist = 1, album = 2, youTubePlaylist = 4, musicAlbum = 8, musicPlaylist = 16, applePlaylist = 32, appleAlbum = 64, soundCloudPlaylist = 128
    case deezerPlaylist = 256, deezerAlbum = 512, amazonPlaylist = 1024, amazonAlbum = 2048
    var isAlbum: Bool { [.album, .musicAlbum, .appleAlbum, .deezerAlbum, .amazonAlbum].contains(self) }
}

/// A playlist or album somewhere else, kept in the library.
struct Kept: Hashable, Sendable, JsonOut {
    var id = "", name = "", owner = ""
    var image: String?
    var kind = Kind.playlist
    var added: String?
    var json: Json { obj(["Id": id, "Name": name, "Owner": owner, "ImageUrl": image, "Kind": kind.rawValue, "Added": added]) }
}
extension Kept { init(_ j: Json) { self.init(id: j["Id"].str ?? "", name: j["Name"].str ?? "", owner: j["Owner"].str ?? "", image: j["ImageUrl"].str, kind: Kind(rawValue: j["Kind"].int ?? 1) ?? .playlist, added: j["Added"].str) } }

/// A playlist of your own.
struct Playlist: Hashable, Sendable, JsonOut {
    var id = "", name = "", about = "", author = ""
    var coverPath: String?
    var coverUrl: String?
    var tracks: [Track] = []
    var created: String?
    var cover: String {
        guard let own = coverPath ?? coverUrl ?? tracks.lazy.compactMap(\.image).first else { return Presets.forId(id, name) }
        return own.hasPrefix("wave:") ? "\(own)|\(name)" : own
    }
    var json: Json { obj(["Id": id, "Name": name, "Description": about, "Author": author, "CoverPath": coverPath, "CoverUrl": coverUrl, "Tracks": tracks, "Created": created]) }
}
extension Playlist {
    init(_ j: Json) { self.init(id: j["Id"].str ?? "", name: j["Name"].str ?? "", about: j["Description"].str ?? "", author: j["Author"].str ?? "", coverPath: j["CoverPath"].str, coverUrl: j["CoverUrl"].str, tracks: Track.list(j["Tracks"]), created: j["Created"].str) }
}

/// (spotAlbum, spotArtist and named: an album on Spotify, an artist on Spotify, and an album known by its name only.)
enum TileKind: String, Sendable { case track = "Track", mix = "Mix", album = "Album", artist = "Artist", playlist = "Playlist", category = "Category", spotAlbum = "SpotAlbum", spotArtist = "SpotArtist", named = "Named" }

/// Something to tap on a page: an album, an artist, a playlist, a mood, a mix or a song.
struct Tile: Hashable, Sendable, JsonOut {
    var kind = TileKind.track
    var title = "", subtitle = ""
    var image: String?
    var id: String?
    var params: String?
    /// A mix's songs, or the row a song plays on through.
    var tracks: [Track] = []
    var index = 0
    var color: Int?
    /// Who it's by, where the line under it says more than that.
    var by = ""
    var about = ""
    /// The letters on a mix's cover: "MIX|1", "KANYE\nWEST".
    var coverText = ""

    var song: Track? { tracks[safe: index] }
    /// The same thing keeps its place in a list when the list changes.
    var key: String { "\(kind.rawValue):\(kind == .mix ? title : id ?? song?.key ?? title):\(index)" }
    static func of(_ t: Track, _ row: [Track], _ index: Int) -> Tile { Tile(kind: .track, title: t.title, subtitle: t.artist, image: t.image, tracks: row, index: index) }
    static func == (a: Tile, b: Tile) -> Bool { a.kind == b.kind && a.key == b.key && a.title == b.title && a.subtitle == b.subtitle && a.image == b.image && a.tracks.count == b.tracks.count && a.song == b.song }
    func hash(into h: inout Hasher) { h.combine(key) }

    var json: Json {
        obj(["kind": kind.rawValue, "title": title, "subtitle": subtitle, "image": image, "id": id, "params": params, "tracks": tracks, "index": index, "color": color, "by": by, "description": about, "cover_text": coverText])
    }
}
extension Tile {
    init(_ j: Json) {
        self.init(kind: TileKind(rawValue: j["kind"].str ?? "") ?? .track, title: j["title"].str ?? "", subtitle: j["subtitle"].str ?? "", image: j["image"].str, id: j["id"].str, params: j["params"].str, tracks: Track.list(j["tracks"]),
                  index: j["index"].int ?? 0, color: j["color"].int, by: j["by"].str ?? "", about: j["description"].str ?? "", coverText: j["cover_text"].str ?? "")
    }
}

/// A row of tiles on a page.
struct Shelf: Hashable, Sendable, JsonOut {
    var title = "", subtitle = ""
    var items: [Tile] = []
    var moreId: String?
    var moreParams: String?
    /// Every tile on show, in lines, instead of one row that goes on sideways.
    var wrap = false
    /// Two lines of tiles that go on sideways together.
    var double = false
    var json: Json { obj(["title": title, "subtitle": subtitle, "items": items, "more_id": moreId, "more_params": moreParams, "wrap": wrap, "double": double]) }
}
extension Shelf {
    init(_ j: Json) { self.init(title: j["title"].str ?? "", subtitle: j["subtitle"].str ?? "", items: j["items"].list.map { Tile($0) }, moreId: j["more_id"].str, moreParams: j["more_params"].str, wrap: j["wrap"].bool ?? false, double: j["double"].bool ?? false) }
}

struct Figure: Hashable, Sendable { var number: String; var what: String }
struct RadioSeed: Hashable, Sendable { var video: String?; var list: String? }

/// A page: a playlist, an album, an artist, a genre...
struct Page: Hashable, Sendable {
    var title = "", subtitle = "", about = ""
    var image: String?
    var banner: String?
    var year = ""
    var songs: [Track] = []
    var songsTitle = ""
    var allSongsId: String?
    var shelves: [Shelf] = []
    var kept: Kept?
    var isArtist = false
    var bio = ""
    var bioFromWikipedia = false
    /// ("73.9M", "monthly listeners")
    var numbers: [Figure] = []
    var radio: RadioSeed?
}

/// A play, as it's remembered.
struct Listen: Hashable, Sendable, JsonOut {
    var key = ""
    var spotifyId: String?
    var title = "", artist = ""
    var image: String?
    var at = ""
    var fraction = 0.0, seconds = 0.0
    var json: Json { obj(["Key": key, "SpotifyId": spotifyId, "Title": title, "Artist": artist, "ImageUrl": image, "AtUtc": at, "Fraction": fraction, "Seconds": seconds]) }
}
extension Listen {
    init(_ j: Json) { self.init(key: j["Key"].str ?? "", spotifyId: j["SpotifyId"].str, title: j["Title"].str ?? "", artist: j["Artist"].str ?? "", image: j["ImageUrl"].str, at: j["AtUtc"].str ?? "", fraction: j["Fraction"].num ?? 0, seconds: j["Seconds"].num ?? 0) }
}
