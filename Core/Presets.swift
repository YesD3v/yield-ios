// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// Yield's own covers, for playlists without a picture: smooth sound waves in eight styles and any color, with the playlist's name on them.
/// Their address is "wave:style:hue|name" (a hue below 0 is grey).
enum Presets {
    static let STYLES = 8
    /// The colors to pick from.
    static let HUES: [Float] = [212, 262, 318, 346, 14, 38, 96, 158, 186, -1]

    /// The cover something without a picture gets by itself: always the same one, on every device.
    static func forId(_ key: String, _ name: String) -> String { let n = sip(Array(key.utf8) + [0xFF]); return "wave:\(n % UInt64(STYLES)):\(num(HUES[Int((n >> 8) % UInt64(HUES.count - 1))]))|\(name)" }
    static func num(_ v: Float) -> String { v == v.rounded(.down) ? "\(Int(v))" : "\(v)" }

    struct Parts { var style: Int, hue: Float, name: String }
    /// "wave:style:hue|name" in parts.
    static func parts(_ url: String) -> Parts? {
        guard url.hasPrefix("wave:") else { return nil }
        let look = String(url.dropFirst(5)).before("|").cut(":")
        guard let s = Int(look[0]), let h = look[safe: 1].flatMap({ Float($0) }) else { return nil }
        return Parts(style: s % STYLES, hue: h, name: url.after("|", or: ""))
    }

    /// SipHash-1-3, as every Yield picks by.
    private static func sip(_ d: [UInt8]) -> UInt64 {
        var v0: UInt64 = 0x736f6d6570736575, v1: UInt64 = 0x646f72616e646f6d, v2: UInt64 = 0x6c7967656e657261, v3: UInt64 = 0x7465646279746573
        func rot(_ v: UInt64, _ n: UInt64) -> UInt64 { v << n | v >> (64 - n) }
        func round() {
            v0 = v0 &+ v1; v1 = rot(v1, 13) ^ v0; v0 = rot(v0, 32)
            v2 = v2 &+ v3; v3 = rot(v3, 16) ^ v2
            v0 = v0 &+ v3; v3 = rot(v3, 21) ^ v0
            v2 = v2 &+ v1; v1 = rot(v1, 17) ^ v2; v2 = rot(v2, 32)
        }
        let whole = d.count / 8 * 8
        for i in stride(from: 0, to: whole, by: 8) {
            let m = (0..<8).reduce(UInt64(0)) { $0 | UInt64(d[i + $1]) << UInt64(8 * $1) }
            v3 ^= m; round(); v0 ^= m
        }
        var m = UInt64(d.count) << 56
        for k in whole..<d.count { m |= UInt64(d[k]) << UInt64(8 * (k - whole)) }
        v3 ^= m; round(); v0 ^= m
        v2 ^= 0xff
        round(); round(); round()
        return v0 ^ v1 ^ v2 ^ v3
    }

    // MARK: - the pictures

    private static func sq(_ v: Float) -> Float { v * v }

    /// How bright a point is, and how far its color leans to one side or the other. `e` is a pixel's width.
    private static func light(_ style: Int, _ x: Float, _ y: Float, _ e: Float) -> (Float, Float) {
        var l: Float, s: Float
        switch style {
        case 0: // Swell: waves behind waves, each lit at its crest.
            l = 0.30 - 0.26 * y; s = -0.7
            for i in 0..<5 {
                let f = Float(i)
                let edge = 0.24 + 0.135 * f + 0.07 * sin(x * (4.2 + 0.7 * f) + f * 1.9) + 0.022 * sin(x * (9 + f) + f * 3.1)
                let on = soft(y, edge - e, edge + e), deep = ((y - edge) / 0.30).clamped(0, 1)
                l = lerp(l, (0.98 - 0.12 * f) * pow(1 - deep, 1.7) + 0.07, on)
                s = lerp(s, -0.5 + 0.35 * f, on)
            }
        case 1: // Strands: thin lines swinging through each other.
            l = 0.07 + 0.10 * max(1 - (sq(x - 0.5) + sq(y - 0.42)).squareRoot() * 1.6, 0)
            let wide = max(e, 0.0032), room = pow(max(sin(.pi * x), 0), 0.9)
            for k in 0..<20 {
                let f = Float(k) / 19
                let swing = sin(x * 5.2 + f * 2.3) * 0.72 + sin(x * 9 - f * 3.2) * 0.28
                let d = abs(y - (0.42 + 0.30 * room * swing * (0.25 + 0.75 * f)))
                if d < 0.12 { l += 0.42 * exp(-sq(d / wide)) + 0.035 * exp(-sq(d / 0.03)) }
            }
            l = min(l, 1); s = x * 2 - 1
        case 2: // Ripples: two of them, meeting.
            let a = (sq(x - 0.28) + sq(y - 0.30)).squareRoot(), b = (sq(x - 0.92) + sq(y - 0.12)).squareRoot()
            let v = 0.5 + 0.27 * sin(a * 44) * (1 - 0.5 * a) + 0.23 * sin(b * 44) * (1 - 0.5 * b)
            l = pow(v.clamped(0, 1), 1.7) * (1.05 - 0.75 * a) + 0.05; s = (a - b) * 1.4
        case 3: // Pulse: a song's bars.
            let n: Float = 13, i = (x * n).rounded(.down), mid = (i + 0.5) / n
            let tall = 0.045 + 0.30 * pow(sin(.pi * mid), 0.8) * (0.35 + 0.65 * abs(sin(i * 1.9) * cos(i * 0.77 + 1)))
            let r = 0.30 / n, dx = abs(x - mid), dy = max(abs(y - 0.40) - tall + r, 0)
            let d = (dx * dx + dy * dy).squareRoot() - r, on = soft(d, e, -e)
            let inside = 0.98 - 0.5 * ((y - 0.40 + tall) / (2 * tall)).clamped(0, 1)
            l = lerp(0.07 + 0.22 * exp(-max(d, 0) * 26), inside, on); s = (y - 0.4) * 2.4
        case 4: // Ridges: lines one in front of the other, high in the middle.
            let n = 21, wide = max(e, 0.0035)
            l = 0.05; s = -1
            for i in stride(from: n - 1, through: 0, by: -1) {
                let f = Float(i)
                let hump = exp(-sq((x - 0.5 - 0.10 * sin(f * 1.3)) / 0.17))
                let rough = 0.55 + 0.45 * (sin(x * 23 + f * 2.1) * cos(x * 11 - f * 1.7))
                let at = 0.16 + 0.034 * f - hump * max(rough, 0.05) * 0.135 - 0.004 * sin(x * 40 + f * 5)
                if y > at - 2 * wide {
                    let line = exp(-sq((y - at) / wide)), under = 0.13 * (1 - ((y - at) / 0.05).clamped(0, 1))
                    l = 0.04 + under + (0.45 + 0.5 * hump) * line; s = f / Float(n) * 2 - 1
                    break
                }
            }
        case 5: // Silk: folds of light.
            let a = sin(x * 3.1 + 1.7 * sin(y * 2.3 + 0.6)), b = sin(y * 3.6 + 1.9 * a + x * 1.7)
            let fold = 0.5 + 0.5 * sin(4.2 * b + 2.4 * a + 3 * (x + y))
            l = 0.05 + 0.85 * pow(fold, 2.1); s = a
        case 6: // Halo: a ring that sings.
            let dx = x - 0.5, dy = y - 0.41, r = (dx * dx + dy * dy).squareRoot(), turn = atan2(dy, dx), wide = max(e, 0.0034)
            l = 0.05 + 0.30 * exp(-sq((r - 0.25) / 0.10))
            if r > 0.1, r < 0.4 {
                for k in 0..<12 {
                    let f = Float(k) / 11
                    let at = 0.245 + 0.012 * (f - 0.5) + (0.012 + 0.05 * f) * sin(turn * 5 + f * 2.6) + 0.022 * sin(turn * 3 - f * 3)
                    l += 0.50 * exp(-sq((r - at) / wide))
                }
            }
            l = min(l, 1); s = dy / max(r, 0.01) * 0.9
        default: // Dusk: a sun over a calm sea.
            let dx = x - 0.5, sky: Float = 0.56, r = (dx * dx + sq(y - 0.40)).squareRoot()
            if y < sky {
                let sun = soft(r, 0.235 + e, 0.235 - e)
                let around = 0.10 + 0.24 * sq(y / sky) + 0.28 * exp(-max(r - 0.235, 0) * 9)
                l = lerp(around, 0.98 - 0.42 * ((y - 0.165) / 0.4).clamped(0, 1), sun); s = lerp(-0.9, 0.7 * (y / sky), max(sun, 0.3))
            } else {
                let deep = (y - sky) / (1 - sky)
                let wave = sin((deep + 0.05).squareRoot() * 62 + sin(x * 9 + deep * 5) * 1.1)
                let wide = 0.20 * (1 - 0.45 * deep) + 0.05 * wave
                let on = soft(abs(dx), wide + 0.03, wide - 0.03) * soft(wave, -0.25, 0.35) * (1 - 0.75 * deep)
                l = 0.09 + 0.05 * max(wave, 0) * (1 - deep) + 0.72 * on; s = 0.5 - deep
            }
        }
        return (l, s)
    }

    /// One of them, `size` pixels wide: smooth, or in dots like the mixes.
    static func paint(_ style: Int, _ hue: Float, _ dotted: Bool, _ size: Int) -> Pixels {
        if dotted { return Covers.dotted(hue, size) { light(style, $0, $1, 0.014).0 } }
        let n = max(size, 64), e = 1 / Float(n), grey = hue < 0
        // The colors along the way, so a pixel only looks its own up.
        let shades = (0..<(33 * 256)).map { i -> UInt32 in
            let lean = Float(i / 256) / 16 - 1, l = Float(i % 256) / 255
            return hslInt((max(hue, 0) + 30 * lean + 360).truncatingRemainder(dividingBy: 360), grey ? 0 : 0.62 + 0.22 * l, 0.045 + (grey ? 0.80 : 0.70) * l)
        }
        var data = [UInt32](repeating: 0, count: n * n)
        data.withUnsafeMutableBufferPointer { all in
            // A row each, on every core there is.
            let d = all.baseAddress!
            DispatchQueue.concurrentPerform(iterations: n) { j in
                let y = (Float(j) + 0.5) * e
                // It's darker where the name stands.
                let dim = 1 - 0.7 * soft(y, 0.44, 0.95)
                for i in 0..<n {
                    let (l, s) = light(style, (Float(i) + 0.5) * e, y, e)
                    d[j * n + i] = shades[Int(((s.clamped(-1, 1) + 1) * 16).rounded()) * 256 + Int((l * dim).clamped(0, 1) * 255)]
                }
            }
        }
        return Pixels(data, n, n)
    }
}
