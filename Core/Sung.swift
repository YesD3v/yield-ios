// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// How a row of lyrics lights up: where the light is in it at a moment, and how far a word has come up by then.
struct Sung {
    /// A word on the screen: when it's sung, and from where to where it goes.
    struct Piece { let start: Double, end: Double, from: Double, to: Double }

    private var times: [Double] = [], places: [Double] = []
    /// How wide the edge of the light is, and which way it goes (1 to the right).
    let soft: Double, way: Double

    /// The light goes through every word exactly while it's sung. It flows into the first one from a little before it, and out of the last one.
    init(_ words: [Piece], soft: Double) {
        self.soft = soft
        way = words.first.map { $0.to >= $0.from } ?? true ? 1 : -1
        guard let first = words.first, let last = words.last else { return }
        add(first.start - 0.16, first.from - way * soft / 2)
        for (i, w) in words.enumerated() {
            add(w.start, w.from)
            add(min(w.end, words[safe: i + 1]?.start ?? .infinity), w.to)
        }
        add(last.end + 0.3, last.to + way * soft / 2)
    }
    private mutating func add(_ t: Double, _ x: Double) { times.append(max(t, (times.last ?? -.infinity) + 0.004)); places.append(x) }

    private func at(_ t: Double) -> Double {
        guard let first = times.first, let last = times.last else { return 0 }
        if t <= first { return places[0] }
        if t >= last { return places[places.count - 1] }
        var lo = 0, hi = times.count - 1
        while hi - lo > 1 { let mid = (lo + hi) / 2; if times[mid] <= t { lo = mid } else { hi = mid } }
        return places[lo] + (places[hi] - places[lo]) * (t - times[lo]) / (times[hi] - times[lo])
    }

    /// Where the middle of the light's edge is. From word to word its pace changes softly: it's the average of a moment.
    func front(_ t: Double) -> Double {
        let near = at(t - 0.045) + at(t + 0.045), far = at(t - 0.09) + at(t + 0.09)
        return (6 * at(t) + 4 * near + far) / 16
    }
    /// All of it is lit, or nothing yet.
    func isOver(_ t: Double) -> Bool { times.last.map { t - 0.09 >= $0 } ?? true }
    func isAhead(_ t: Double) -> Bool { times.first.map { t + 0.09 <= $0 } ?? false }

    /// How far a word has come up (0...1). It sets off softly a moment before it's sung, takes at least about half a second however short the
    /// word is, and settles without a stop.
    static func up(_ t: Double, _ start: Double, _ long: Double) -> Double {
        let s = t - start + 0.07
        if s <= 0 { return 0 }
        let w = (5.4 / max(long, 0.45)).clamped(4.4, 12)
        return 1 - (1 + w * s) * exp(-w * s)
    }
    /// How much a word glows (0...1): only the ones that are held.
    static func glow(_ t: Double, _ start: Double, _ long: Double) -> Double {
        if long < 0.8 || t <= start || t >= start + long { return 0 }
        let v = sin(.pi * (t - start) / long)
        return v * v * min((long - 0.8) / 1.2, 1)
    }
}
