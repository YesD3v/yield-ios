// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// An album that's in the Library because songs of yours are from it.
struct FromSongs: Sendable {
    let key: String
    /// Everybody on its songs, like the key.
    private(set) var names: Set<String>
    private(set) var songs: [Track] = []

    var title: String { songs.map(\.album).min { $0.count < $1.count } ?? "" }
    /// Whoever most of the songs are by.
    var artist: String { Dictionary(grouping: songs, by: \.primaryArtist).max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.key ?? "" }
    /// What the Library calls it.
    var name: String { "album:\(FromSongs.albumKey(title))|\(FromSongs.albumKey(artist))" }
    /// What it's called among the ones that were taken out: its name and one of its artists. (More songs of it may come, by others as well.)
    var away: String {
        let first = FromSongs.albumKey(String(artist.split { $0 == "," || $0 == "&" }.first ?? ""))
        return "\(key)|\(names.contains(first) ? first : names.min() ?? "")"
    }
    func isAway(_ hidden: [String]) -> Bool {
        hidden.contains { h in
            let p = h.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            return p.count == 2 && p[0] == key && (names.contains(p[1]) || p[1].isEmpty && names.isEmpty)
        }
    }

    /// An album's name without its editions: "Graduation (Deluxe Edition)" is "graduation".
    static func albumKey(_ s: String) -> String {
        var deep = 0, out = ""
        for c in s.lowercased().before(" - ") { if c == "(" || c == "[" { deep += 1 } else if c == ")" || c == "]" { deep = max(deep - 1, 0) } else if deep == 0 { out.append(c) } }
        return squash(out)
    }

    /// Every album these songs come from: "VULTURES 1" by "¥$, Kanye West" and by "Kanye West" is one album, and two that only share a name stay apart.
    static func of(_ all: [Track]) -> [FromSongs] {
        var byName: [String: [FromSongs]] = [:], keys: [String: String] = [:]
        func key(_ s: String) -> String { if let k = keys[s] { return k }; let k = FromSongs.albumKey(s); keys[s] = k; return k }
        for s in all {
            if s.album.isEmpty || s.album == "YouTube" || s.localPath != nil { continue }
            let k = key(s.album)
            if k.isEmpty { continue }
            var g = FromSongs(key: k, names: Set(s.artist.split { $0 == "," || $0 == "&" }.map { key(String($0)) }.filter { !$0.isEmpty }))
            var groups = byName[k] ?? []
            let mine = g.names
            for h in groups where !h.names.isDisjoint(with: mine) { g.names.formUnion(h.names); g.songs += h.songs }
            groups.removeAll { !$0.names.isDisjoint(with: mine) }
            g.songs.append(s)
            byName[k] = groups + [g]
        }
        return Array(byName.values.joined())
    }
}
