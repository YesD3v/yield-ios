// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation
import Synchronization

/// The line between the thread that makes the sound and the one that plays it: about two and a half seconds, going round and round. What was
/// heard a moment ago is still in it, for everything on screen that moves with the music.
final class Ring: @unchecked Sendable {
    static let RATE = 48000.0
    private static let SIZE = 1 << 17, MASK = SIZE - 1
    /// How many samples it takes to go quiet, or loud again: five milliseconds, so nothing clicks.
    private static let FADE: Float = 1 / 240

    private let data = Samples(SIZE * 2)
    private let written = Atomic<Int>(0), taken = Atomic<Int>(0)
    /// Everything before this isn't wanted any more.
    private let from = Atomic<Int>(0)
    private let open_ = Atomic<Bool>(false)
    /// Places that somebody wants to know about: when the next song starts, and when everything's over.
    private let mark = Atomic<Int>(.max)
    private let empty_ = Atomic<Bool>(true)
    private let still = Atomic<Bool>(true)
    // Which sample goes out when; the number goes up before and after they change, so a half written pair isn't used.
    private let turn = Atomic<Int>(0), sample = Atomic<Int>(0), host = Atomic<UInt64>(0)
    private var level: Float = 0
    /// Rung when a place somebody wants to know about went by.
    let bell = DispatchSemaphore(value: 0)

    var end: Int { written.load(ordering: .acquiring) }
    var read: Int { max(taken.load(ordering: .acquiring), from.load(ordering: .acquiring)) }
    /// How many samples are ready to be played.
    var ahead: Int { end - read }
    var isOpen: Bool { get { open_.load(ordering: .relaxed) } set { open_.store(newValue, ordering: .releasing) } }
    /// It should be playing, and there's nothing there.
    var isEmpty: Bool { empty_.load(ordering: .relaxed) }
    /// Samples go out right now.
    var isMoving: Bool { !still.load(ordering: .relaxed) }
    func watch(_ place: Int) { mark.store(place, ordering: .releasing) }

    // MARK: the thread that makes it

    func write(_ s: UnsafePointer<Float>, _ frames: Int) {
        var at = written.load(ordering: .relaxed), left = frames, s = s
        while left > 0 {
            let i = at & Ring.MASK, n = min(left, Ring.SIZE - i)
            (data.p + i * 2).update(from: s, count: n * 2)
            at += n; left -= n; s += n * 2
        }
        written.store(at, ordering: .releasing)
    }
    /// Everything that isn't played yet is thrown away.
    func clear() { from.store(written.load(ordering: .relaxed), ordering: .releasing); mark.store(.max, ordering: .releasing) }

    // MARK: the thread that plays it (it never waits)

    func play(_ n: Int, _ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ when: UInt64, _ long: UInt64) {
        let end = written.load(ordering: .acquiring), from = from.load(ordering: .acquiring), open = open_.load(ordering: .acquiring)
        let was = taken.load(ordering: .relaxed), d = data.p
        var at = was, moved = false
        for i in 0..<n {
            if at < from, level <= 0 || at >= end { at = from; level = 0 }
            if at >= end { level = 0; l[i] = 0; r[i] = 0; continue }
            level = at >= from && open ? min(level + Ring.FADE, 1) : level - Ring.FADE
            if level <= 0 { level = 0; l[i] = 0; r[i] = 0; continue }
            let k = (at & Ring.MASK) * 2
            l[i] = d[k] * level
            r[i] = d[k + 1] * level
            at += 1
            moved = true
        }
        taken.store(at, ordering: .releasing)
        still.store(!moved, ordering: .relaxed)
        empty_.store(open && at >= end, ordering: .relaxed)
        turn.wrappingAdd(1, ordering: .acquiringAndReleasing)
        sample.store(at, ordering: .relaxed)
        host.store(when &+ long, ordering: .relaxed)
        turn.wrappingAdd(1, ordering: .acquiringAndReleasing)
        let m = mark.load(ordering: .acquiring)
        if was < m, at >= m { bell.signal() }
    }

    // MARK: everybody else

    /// The sample that's heard at a time. `late`: how long the sound takes from here to the ear. `ticks`: how many of the clock's ticks make a second.
    func heard(_ now: UInt64, _ late: Double, _ ticks: Double) -> Int {
        for _ in 0..<8 {
            let t = turn.load(ordering: .acquiring)
            let s = sample.load(ordering: .relaxed), h = host.load(ordering: .relaxed)
            guard t & 1 == 0, turn.load(ordering: .acquiring) == t else { continue }
            if still.load(ordering: .relaxed) || h == 0 { return max(s, from.load(ordering: .relaxed)) }
            let until = Double(Int64(bitPattern: h &- now)) / ticks + late
            return min(s - Int((until * Ring.RATE).rounded()), end)
        }
        return read
    }
    /// The last samples up to that one, left and right together, the oldest first.
    func look(_ out: UnsafeMutablePointer<Float>, _ n: Int, _ upTo: Int) {
        let d = data.p, from = upTo - n
        for i in 0..<n { let k = ((from + i) & Ring.MASK) * 2; out[i] = from + i < 0 ? 0 : (d[k] + d[k + 1]) * 0.5 }
    }
}
