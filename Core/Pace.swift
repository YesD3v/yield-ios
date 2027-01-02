// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// How much is asked of YouTube when nobody waits for it: whoever asks for a lot at once is turned away, and then songs don't play either. So many an hour go out at once,
/// and from then on one every so often. Like the desktop's `manners.rs`. (Times are in seconds.)
struct Pace: Sendable {
    let many: Int, apart: Double
    private var all: [Double] = [], refused: Double?
    static var now: Double { ProcessInfo.processInfo.systemUptime }

    init(many: Int, apart: Double) { self.many = many; self.apart = apart }

    mutating func asked(refused no: Bool, _ now: Double) { all.append(now); if no { refused = now } }
    /// How long the next one waits. Nil: it was refused a while ago, so it's for another time.
    mutating func wait(_ now: Double) -> Double? {
        if let r = refused, now - r < 30 * 60 { return nil }
        all.removeAll { now - $0 > 3600 }
        if all.count < many { return 0 }
        let left = max(apart - (now - all.last!), 0)
        if left == 0 { all.append(now) } // (somebody else who waited as long doesn't go at the same moment)
        return left
    }
}

/// What was asked of YouTube in the last hour, by kind.
struct Count: Sendable {
    private var all: [(at: Double, kind: String)] = []
    private static let KINDS: Set<String> = ["search", "browse", "next", "player"]

    // (More than this nobody asks in an hour, and if somebody did, it's enough to see that.)
    mutating func add(_ kind: String, _ now: Double) { all.append((now, Count.KINDS.contains(kind) ? kind : "other")); if all.count > 2000 { all.removeFirst() } }
    mutating func many(_ now: Double) -> Int { if let f = all.first, now - f.at > 3600 { all.removeAll { now - $0.at > 3600 } }; return all.count }
    /// "64: 30 search, 20 next, 14 player"
    mutating func say(_ now: Double) -> String {
        let n = many(now), kinds = Dictionary(grouping: all, by: \.kind).mapValues(\.count).sorted { ($1.value, $0.key) < ($0.value, $1.key) }
        return "\(n): " + kinds.map { "\($0.value) \($0.key)" }.joined(separator: ", ")
    }
}

/// Only for this phone, and its log: when YouTube refuses, that says what it was too much of.
enum Questions {
    private static let count = Guarded(Count()), said = Guarded<Double?>(nil)
    static func add(_ kind: String) { count.with { $0.add(kind, Pace.now) } }
    /// A lot was asked already: what nobody waits for is left for later. (YouTube takes about a thousand questions an hour from somebody without an account.)
    static var crowded: Bool { count.with { $0.many(Pace.now) } >= 400 }
    static var words: String { count.with { $0.say(Pace.now) } }
    static func refused(_ kind: String, _ code: Int) {
        guard said.with({ if let s = $0, Pace.now - s < 600 { return false }; $0 = Pace.now; return true }) else { return }
        Store.log("youtube: \(kind) says \(code); asked in the last hour: \(words)")
    }
}
