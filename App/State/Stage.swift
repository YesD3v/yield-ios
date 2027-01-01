// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// What the app shows, and what its buttons do: this phone's player, or the one of a device that's controlled from here (`Sync.drive`). Every page
/// asks this one and not `deck`, so the whole app is a remote as soon as another device is picked. What's only about the sound of this phone
/// (the equalizer, the sleep timer, the lock screen) stays with `deck`.
@MainActor let stage = Stage()
@MainActor final class Stage {
    /// Another device is controlled.
    var isFar: Bool { sync.driving != nil }
    private var now: Sync.Now? { sync.driving.flatMap { sync.there[$0] } }
    private func order(_ what: String, _ more: Json = obj([:])) { if let d = sync.driving { sync.order(d, what, more) } }
    /// Shown at once, until the other one says how it is.
    private func guess(_ f: (inout Sync.Now) -> Void) { if let d = sync.driving { sync.guess(d, f) } }

    var current: Track? { isFar ? now?.song : deck.current }
    var playing: Bool { isFar ? now?.playing ?? false : deck.playing }
    var busy: Bool { isFar ? now != nil && !sync.reaches : deck.busy }
    var length: Double { isFar ? now?.length ?? 0 : deck.length }
    var position: Double { position(at: Date()) }
    func position(at d: Date) -> Double { isFar ? now?.position(d) ?? 0 : deck.position(at: d) }
    var buffered: Double { isFar ? 0 : deck.buffered }
    var shuffle: Bool { isFar ? now?.shuffle ?? 0 > 0 : deck.shuffle }
    var smart: Bool { isFar ? now?.shuffle == 2 : deck.smart }
    var repeats: Repeat { isFar ? Repeat(rawValue: now?.repeats ?? 0) ?? .off : deck.repeats }
    var volume: Double { now?.volume ?? 0 }
    var version: Int { isFar ? sync.jumps : deck.version }
    var jumps: Int { sync.jumps + deck.jumps }
    var looking: Bool { !isFar && deck.looking }

    // MARK: - the keys

    func toggle() { if isFar { guess { $0.playing.toggle() }; order("toggle") } else { deck.toggle() } }
    func pause() { if isFar { if playing { guess { $0.playing = false }; order("pause") } } else { deck.pause() } }
    func skip() { if isFar { order("next") } else { deck.skip(byHand: true) } }
    func previous() { if isFar { order("previous") } else { deck.previous() } }
    func seek(_ to: Double) { if isFar { guess { $0.at = max(to, 0) }; order("seek", obj(["at": max(to, 0)])) } else { deck.seek(to) } }
    func toggleShuffle() { if isFar { guess { $0.shuffle = $0.shuffle == 0 ? 1 : 0 }; order("shuffle") } else { deck.toggleShuffle() } }
    func cycleRepeat() { if isFar { guess { $0.repeats = ($0.repeats + 1) % 3 }; order("repeat") } else { deck.cycleRepeat() } }
    func loud(_ to: Double) { guess { $0.volume = to }; order("volume", obj(["to": to])) }

    /// Whether the song that's on is a liked one. It's that device's library that counts.
    func isLiked(_ s: Track) -> Bool { if isFar, let now, now.song?.key == s.key { return now.liked }; return app.isLiked(s) }
    func toggleLike(_ s: Track) { if isFar, now?.song?.key == s.key { guess { $0.liked.toggle() }; order("like", obj(["key": s.key])) } else { app.toggleLike(s) } }

    // MARK: - starting something

    func staysSilent(_ s: Track) -> Bool { deck.staysSilent(s) }

    /// Starts a list of songs; nil lets shuffle pick the first.
    func list(_ all: [Track], _ start: Int?, picked: Bool = false) { if isFar { send(all, start, nil, picked) } else { deck.list(all, start, picked: picked) } }
    func all(_ songs: [Track], shuffled: Bool) { if isFar { send(songs, shuffled ? nil : 0, shuffled, false) } else { deck.all(songs, shuffled: shuffled) } }
    func tapped(_ songs: [Track], _ at: Int) {
        guard isFar else { return deck.tapped(songs, at) }
        guard let s = songs[safe: at], !staysSilent(s) else { return }
        switch app.set.tapSong { case "only": list([s], 0, picked: true); case "next": queue([s], next: true); case "queue": queue([s], next: false); default: list(songs, at) }
    }
    /// (Found here, and then started wherever that is.)
    func radio(_ s: Track) { deck.radio(s) }
    func artistMix(_ r: RadioSeed) { deck.artistMix(r) }
    /// (Of a very long list the songs around the one that was tapped.)
    private static let MOST = 3000
    private func send(_ all: [Track], _ at: Int?, _ shuffled: Bool?, _ picked: Bool) {
        if all.isEmpty { return }
        let from = min(max((at ?? 0) - 300, 0), max(all.count - Stage.MOST, 0)), part = Array(all[from..<min(from + Stage.MOST, all.count)]), first = at.map { min(max($0 - from, 0), part.count - 1) }
        if let first {
            let s = part[first]
            guess { n in
                (n.song, n.cover, n.liked, n.playing, n.at, n.length) = (s, Links.cover(s), app.isLiked(s), true, 0, s.duration)
                n.queue = part[(first + 1)...].prefix(60).enumerated().map { Sync.Next(song: $1, queued: false, at: first + 1 + $0) }
            }
        }
        order("start", obj(["songs": part.map(sync.taken), "at": first, "shuffled": shuffled, "picked": picked]))
    }

    // MARK: - the queue

    func coming(_ most: Int = .max) -> [Play.Coming] { isFar ? (now?.queue ?? []).prefix(most).map { Play.Coming(song: $0.song, queued: $0.queued, at: $0.at) } : deck.coming(most) }
    var history: [Track] { isFar ? [] : deck.history }
    func isFound(_ c: Play.Coming) -> Bool { !isFar && deck.isFound(c) }
    func isPick(_ t: Track) -> Bool { !isFar && deck.isPick(t) }

    func queue(_ all: [Track], next: Bool) {
        guard isFar, let d = sync.driving else { return deck.queue(all, next: next) }
        sync.add(all, to: d, next: next)
    }
    private func place(_ c: Play.Coming) -> Json { obj(["queued": c.queued, "at": c.at]) }
    func play(_ c: Play.Coming) { if isFar { guess { $0.song = c.song; $0.cover = Links.cover(c.song); $0.at = 0; $0.length = c.song.duration; $0.playing = true }; order("go", place(c)) } else { deck.play(c) } }
    func takeOut(_ c: Play.Coming) { if isFar { guess { $0.queue.removeAll { $0.queued == c.queued && $0.at == c.at } }; order("take", place(c)) } else { deck.takeOut(c) } }
    func move(_ from: Int, _ to: Int) {
        guard isFar else { return deck.move(from, to) }
        guess { if $0.queue.indices.contains(from), $0.queue.indices.contains(to) { $0.queue.insert($0.queue.remove(at: from), at: to) } }
        order("move", obj(["from": from, "to": to]))
    }
    func clear() { if isFar { guess { $0.queue = [] }; order("clear") } else { deck.clear() } }

    // MARK: -

    /// Something else is on, or another device is controlled: the words have to be the right ones.
    func turned() { if let s = current { verses.load(s, length) } else { verses.forget() } }
}
