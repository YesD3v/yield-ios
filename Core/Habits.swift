// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// What you skip, and what that says. A song skipped again and again isn't picked any more. An artist only counts less when most of their songs are
/// skipped: whoever hears one artist all day and skips a few songs still gets that artist. It's worked out from the history on this phone, and stays
/// there. (The desktop's `habits.rs` and Android's `Habits.kt` do the same.)
struct Habits: Sendable {
    private var songs: [String: (title: String, artist: String)] = [:]
    /// How much an artist is still picked: 1 is as usual, 0 not at all.
    private var artists: [String: (left: Double, name: String)] = [:]
    private static let kept = Guarded(Habits())
    static var now: Habits { get { kept.value } set { kept.value = newValue } }

    /// After this many days a skip or a play counts half as much, so everything gets another chance some day. And from `ENOUGH` on a song isn't picked.
    private static let LIFE = 120.0, ENOUGH = 1.7

    func artist(_ name: String) -> Double { artists[name.lowercased()]?.left ?? 1 }
    private static func main(_ artist: String) -> String { names(artist).first?.lowercased() ?? "" }

    /// Whether Yield leaves it out of what it picks.
    func out(_ s: Track) -> Bool {
        if songs.isEmpty && artists.isEmpty { return false }
        let key = Not.titleKey(s.title, s.artist)
        if songs[key] != nil { return true }
        // (An artist who counts half: half of their songs, and always the same ones.)
        let left = artist(Habits.main(s.artist))
        return left < 1 && Double(key.utf8.reduce(UInt32(7)) { $0 &* 31 &+ UInt32($1) } % 100) >= left * 100
    }

    /// What's left out, for Settings: what it's allowed again by, its name, and whose song it is.
    struct Left: Identifiable, Hashable, Sendable { let id: String, name: String, who: String }
    var list: [Left] {
        songs.map { Left(id: $0.key, name: $0.value.title, who: $0.value.artist) }.sorted { $0.name.lowercased() < $1.name.lowercased() }
            + artists.filter { $0.value.left <= 0.3 }.map { Left(id: $0.key, name: $0.value.name, who: "") }.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }
    func more(than old: Habits) -> Bool { songs.keys.contains { old.songs[$0] == nil } || artists.contains { k, v in v.left < old.artist(k) } }

    /// Looks for a certain song: one after the other, a few seconds each. That says little about the ones on the way.
    private static func searching(_ heard: [Listen]) -> Set<Int> {
        var out = Set<Int>(), from = 0
        for n in 0...heard.count {
            if n < heard.count, heard[n].seconds <= 6, heard[n].fraction < 0.4 { continue }
            if n - from >= 4 { out.formUnion(from..<n) }
            from = n + 1
        }
        return out
    }

    /// `heard` has the newest first. `again`: what was allowed once more, and when; skips from before that are forgotten.
    static func learn(_ heard: [Listen], _ liked: [Track], _ again: [String: String]) -> Habits {
        struct Count { let title: String, artist: String; var skips = 0.0, plays = 0.0 }
        struct Sum { let name: String; var skips = 0.0, plays = 0.0, n = 0 }
        var songs: [String: Count] = [:]
        let searching = searching(heard)
        for (n, l) in heard.enumerated() {
            let key = Not.titleKey(l.title, l.artist), signal = l.fraction >= 0.8 ? 1 : l.fraction >= 0.4 ? 0.5 : l.seconds < 30 ? -1 : -0.35
            let s = signal * pow(0.5, Store.daysSince(l.at) / LIFE) * (searching.contains(n) ? 0.3 : 1)
            var c = songs[key] ?? Count(title: l.title, artist: l.artist)
            if s > 0 { c.plays += s } else if !(again[key].map { $0 > l.at } ?? false), !(again[main(l.artist)].map { $0 > l.at } ?? false) { c.skips -= s }
            songs[key] = c
        }
        let loved = Set(liked.map { Not.titleKey($0.title, $0.artist) })
        var artists: [String: Sum] = [:]
        for (key, c) in songs {
            let who = main(c.artist)
            var a = artists[who] ?? Sum(name: names(c.artist).first ?? "")
            // (One song that's skipped ten times is still only one song.)
            a.skips += min(max(c.skips - c.plays * 0.5, 0), 1)
            a.plays += c.plays
            if c.skips > 0.5, c.skips > c.plays, !loved.contains(key) { a.n += 1 }
            artists[who] = a
        }
        for s in liked { artists[main(s.artist)]?.plays += 3 }
        var out = Habits()
        for (k, c) in songs where c.skips - c.plays * 0.8 >= ENOUGH && !loved.contains(k) { out.songs[k] = (c.title, c.artist) }
        for (k, a) in artists where a.n >= 3 && !k.isEmpty {
            let left = min(max(1 - (a.skips / (a.skips + a.plays + 1) - 0.45) / 0.35, 0), 1)
            if left < 1 { out.artists[k] = (left, a.name) }
        }
        return out
    }
}
