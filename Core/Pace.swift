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
