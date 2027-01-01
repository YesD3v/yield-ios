// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// Surround in stereo: the middle, where the voices are, and what's behind go to both sides.
enum Surround {
    /// In what order a file has its channels: WAV and FLAC start with the left, AAC and ALAC with the middle, Opus has the middle between the two.
    enum Order { case left, middle, between }

    /// How much of each channel goes to the left and to the right.
    static func weights(_ channels: Int, _ order: Order) -> [(l: Float, r: Float)] {
        // L and R; C the middle; B the bass, which two speakers have on their own; l and r beside or behind; c behind in the middle.
        let places: [Order: [Int: String]] = [
            .left: [3: "LRC", 4: "LRlr", 5: "LRClr", 6: "LRCBlr", 7: "LRCBclr", 8: "LRCBlrlr"],
            .middle: [3: "CLR", 4: "CLRc", 5: "CLRlr", 6: "CLRlrB", 7: "CLRlrcB", 8: "ClrLRlrB"],
            .between: [3: "LCR", 4: "LRlr", 5: "LCRlr", 6: "LCRlrB", 7: "LCRlrcB", 8: "LCRlrlrB"],
        ]
        if channels <= 1 { return [(1, 1)] }
        guard channels > 2, let all = places[order]?[channels] else { return [(1, 0), (0, 1)] + Array(repeating: (0, 0), count: max(channels - 2, 0)) }
        // (All of them at once are louder than two can be.)
        let k: Float = 0.6, part: Float = 0.707 * k
        return all.map { c in
            switch c { case "L": return (k, 0); case "R": return (0, k); case "C": return (part, part); case "l": return (part, 0); case "r": return (0, part); case "c": return (0.5 * k, 0.5 * k); default: return (0, 0) }
        }
    }

    static func put(_ s: UnsafePointer<Float>, _ frames: Int, _ weights: [(l: Float, r: Float)], _ d: UnsafeMutablePointer<Float>) {
        let n = weights.count
        weights.withUnsafeBufferPointer { w in
            for i in 0..<frames {
                var l: Float = 0, r: Float = 0
                for c in 0..<n { let v = s[i * n + c]; l += v * w[c].l; r += v * w[c].r }
                d[i * 2] = l
                d[i * 2 + 1] = r
            }
        }
    }
}
