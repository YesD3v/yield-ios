// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// A color, its parts 0...1.
struct RGB: Hashable, Sendable {
    var r: Float, g: Float, b: Float
    var a: Float = 1
    init(_ r: Float, _ g: Float, _ b: Float, _ a: Float = 1) { self.r = r; self.g = g; self.b = b; self.a = a }
    /// From 0xAARRGGBB.
    init(_ v: UInt32) { self.init(Float(v >> 16 & 255) / 255, Float(v >> 8 & 255) / 255, Float(v & 255) / 255, Float(v >> 24 & 255) / 255) }
    static let white = RGB(1, 1, 1), black = RGB(0, 0, 0)
    func fade(_ by: Float) -> RGB { RGB(r, g, b, a * by) }
    func alpha(_ v: Float) -> RGB { RGB(r, g, b, v) }
    /// Straight from one to the other, part by part.
    func mix(_ to: RGB, _ t: Float) -> RGB { func m(_ a: Float, _ b: Float) -> Float { (a + (b - a) * t).clamped(0, 1) }; return RGB(m(r, to.r), m(g, to.g), m(b, to.b), m(a, to.a)) }
    var light: Float { 0.299 * r + 0.587 * g + 0.114 * b }
    /// "#RRGGBB"
    init?(_ s: String) { let h = s.trimmed.without(prefix: "#"); guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }; self.init(0xFF000000 | v) }
    var text: String { String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded())) }
}

/// Pixels as 0xAARRGGBB.
final class Pixels: @unchecked Sendable {
    var data: [UInt32]
    let w: Int, h: Int
    init(_ data: [UInt32], _ w: Int, _ h: Int) { self.data = data; self.w = w; self.h = h }
    func rgb(_ i: Int) -> (Float, Float, Float) { let v = data[i]; return (Float(v >> 16 & 255) / 255, Float(v >> 8 & 255) / 255, Float(v & 255) / 255) }
}

// MARK: - hue, saturation, lightness

/// Hue in degrees, the others 0...1.
func hslOf(_ r: Float, _ g: Float, _ b: Float) -> (h: Float, s: Float, l: Float) {
    let hi = max(r, g, b), lo = min(r, g, b), l = (hi + lo) / 2, d = hi - lo
    if d <= 0 { return (0, 0, l) }
    let s = l > 0.5 ? d / (2 - hi - lo) : d / (hi + lo)
    let h = 60 * (hi == r ? (g - b) / d + (g < b ? 6 : 0) : hi == g ? (b - r) / d + 2 : (r - g) / d + 4)
    return (h, s, l)
}
func hslOf(_ c: RGB) -> (h: Float, s: Float, l: Float) { hslOf(c.r, c.g, c.b) }

private func part(_ n: Float, _ h: Float, _ a: Float, _ l: Float) -> Float {
    let k = ((n + h / 30).truncatingRemainder(dividingBy: 12) + 12).truncatingRemainder(dividingBy: 12)
    return l - a * min(k - 3, 9 - k).clamped(-1, 1)
}
func hsl(_ h: Float, _ s: Float, _ l: Float) -> RGB { let a = s * min(l, 1 - l); return RGB(part(0, h, a, l).clamped(0, 1), part(8, h, a, l).clamped(0, 1), part(4, h, a, l).clamped(0, 1)) }
/// As 0xFFRRGGBB.
func hslInt(_ h: Float, _ s: Float, _ l: Float) -> UInt32 {
    let c = hsl(h, s, l)
    func b(_ v: Float) -> UInt32 { UInt32((v * 255).clamped(0, 255)) }
    return 0xFF000000 | b(c.r) << 16 | b(c.g) << 8 | b(c.b)
}

/// Hue in degrees, strength and brightness 0...1.
func hsvOf(_ c: RGB) -> (h: Float, s: Float, v: Float) {
    let hi = max(c.r, c.g, c.b), span = hi - min(c.r, c.g, c.b)
    let hue: Float = span <= 0 ? 0 : hi == c.r ? (c.g - c.b) / span + 6 : hi == c.g ? (c.b - c.r) / span + 2 : (c.r - c.g) / span + 4
    return ((hue * 60).truncatingRemainder(dividingBy: 360), hi > 0 ? span / hi : 0, hi)
}
func hsv(_ h: Float, _ s: Float, _ v: Float) -> RGB {
    func p(_ n: Float) -> Float { let k = (n + h / 60).truncatingRemainder(dividingBy: 6); return (v - v * s * min(k, 4 - k).clamped(0, 1)).clamped(0, 1) }
    return RGB(p(5), p(3), p(1))
}

/// Rises softly from 0 at `a` to 1 at `b`.
func soft(_ x: Float, _ a: Float, _ b: Float) -> Float { let t = ((x - a) / (b - a)).clamped(0, 1); return t * t * (3 - 2 * t) }
func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

// MARK: - what a cover gives the page behind the music

/// A picture's dominant color, and how much it dominates (0...1).
struct MainColor: Hashable, Sendable { var color: RGB; var much: Float }

/// A cover's main color as an accent: light enough to read on black (or deep enough on white), soft, not neon. The less a cover is about
/// color, the closer it gets to the soft white (or ink) of a black and white one.
func accentFromCover(_ main: MainColor?, _ light: Bool) -> RGB {
    let plain = RGB(light ? 0xFF2C2D2B : 0xFFECECE8)
    guard let main else { return plain }
    let (h, s, _) = hslOf(main.color)
    let full = light ? hsl(h, (s * 1.15).clamped(0.45, 0.8), h > 40 && h < 190 ? 0.29 : 0.4) : hsl(h, (s * 1.2).clamped(0.45, 0.88), 0.81)
    return plain.mix(full, main.much)
}
/// The hue covers are drawn in to go along with a picture. Below 0 is grey, for a black and white one.
func hueOf(_ main: MainColor?) -> Float { main.map { $0.much > 0.3 ? hslOf($0.color).h.rounded() : -1 } ?? -1 }

/// A picked color, unless it can't be read on this ground.
func accentFromChoice(_ c: RGB, _ light: Bool) -> RGB {
    let (h, s, l) = hslOf(c)
    if !light { return l >= 0.62 ? c : hsl(h, s, 0.62) }
    let deepest: Float = h > 40 && h < 190 ? 0.3 : 0.42
    return l <= deepest ? c : s < 0.12 ? RGB(0xFF3A3B39) : hsl(h, s.clamped(0.4, 0.82), deepest)
}

/// What a cover gives the page behind the music.
struct Mood: Hashable, Sendable {
    /// Its upper left half, its lower right half and all of it: colors dark enough for white words.
    var a: RGB, b: RGB, c: RGB
    var main: MainColor?
    /// Its colors at nine places, a row at a time: what the living background is made of.
    var nine: [RGB]
    /// How bright it is where buttons (at its top) and a name (at its lower end) stand on it, 0...1.
    var top: Float = 0, low: Float = 0
    /// How much of it is so bright that white words get lost on it, 0...1.
    var glare: Float = 0
    var hue: Float { hueOf(main) }
}

/// The average, more vivid, and dark enough for white words on it. Covers without much color stay neutral.
private func tune(_ s: [Float], _ much: Float) -> RGB {
    let r = s[0] / s[3], g = s[1] / s[3], b = s[2] / s[3]
    let (h, sat, l) = hslOf(r, g, b)
    let tint = ((max(r, g, b) - min(r, g, b) - 0.03) / 0.12).clamped(0, 1)
    // (A plain cover with a little color on it stays plain.)
    return hsl(h, min(sat * 1.65 * tint, 1) * (0.12 + 0.88 * much), l.clamped(0.10 + 0.16 * tint, 0.48))
}

/// It's the range of hues that fills most of the picture, set against everything white and grey around it: Yeezus is a white cover, whatever
/// the red on it and the shimmer of its disc. (What's black hardly counts: on a black cover the little there is to see gives it its color.)
/// nil if it's black and white.
func mainColor(_ p: Pixels) -> MainColor? {
    var bins = [[Float]](repeating: [Float](repeating: 0, count: 6), count: 36)
    let n = p.w * p.h
    var plain: Float = 0
    for i in 0..<n {
        let (r, g, b) = p.rgb(i)
        let chroma = max(r, g, b) - min(r, g, b), on = soft(chroma, 0.05, 0.17)
        plain += (1 - on) * pow(0.299 * r + 0.587 * g + 0.114 * b, 1.5)
        if on > 0 {
            // How much it fills picks the hue (vivid counts a little more); its most vivid parts say how it looks.
            let w = on * chroma * chroma, k = Int(hslOf(r, g, b).h / 10) % 36
            bins[k][0] += r * w; bins[k][1] += g * w; bins[k][2] += b * w; bins[k][3] += w; bins[k][4] += on * (0.2 + 0.8 * chroma); bins[k][5] += on
        }
    }
    func around(_ k: Int, _ reach: Int, _ c: Int) -> Float { ((36 - reach)...(36 + reach)).reduce(0) { $0 + bins[(k + $1) % 36][c] } }
    let best = (0..<36).max { around($0, 1, 4) < around($1, 1, 4) }!
    let total = around(best, 1, 3), fills = around(best, 2, 5)
    if fills / Float(n) <= 0.004 || total <= 0 { return nil }
    return MainColor(color: RGB(around(best, 1, 0) / total, around(best, 1, 1) / total, around(best, 1, 2) / total), much: soft(fills / (fills + plain), 0.3, 0.62))
}

func mood(_ p: Pixels) -> Mood {
    let main = mainColor(p), much = main?.much ?? 0
    var a = [Float](repeating: 0, count: 4), b = a, all = a
    var nine = [[Float]](repeating: a, count: 9), light = [Float](repeating: 0, count: p.w * p.h)
    for y in 0..<p.h {
        for x in 0..<p.w {
            let i = y * p.w + x
            let (r, g, bl) = p.rgb(i)
            light[i] = 0.299 * r + 0.587 * g + 0.114 * bl
            let chroma = max(r, g, bl) - min(r, g, bl)
            let weight = 0.15 + chroma * chroma * (0.1 + 0.9 * much) // (a little color on a plain cover doesn't tint it all)
            func add(_ s: inout [Float]) { s[0] += r * weight; s[1] += g * weight; s[2] += bl * weight; s[3] += weight }
            if x * p.h + y * p.w < p.w * p.h { add(&a) } else { add(&b) }
            add(&all)
            add(&nine[min(y * 3 / p.h, 2) * 3 + min(x * 3 / p.w, 2)])
        }
    }
    let sorted = light.sorted()
    func bright(_ from: Float, _ to: Float) -> Float { let r = (Int(Float(p.h) * from) * p.w)..<(Int(Float(p.h) * to) * p.w); return r.isEmpty ? 0 : light[r].reduce(0, +) / Float(r.count) }
    return Mood(a: tune(a, much), b: tune(b, much), c: tune(all, much), main: main, nine: nine.map { tune($0, max(much, 0.25)) }, top: bright(0.06, 0.26), low: bright(0.7, 0.95), glare: soft(sorted[sorted.count * 4 / 5], 0.56, 0.88))
}

/// A SHA-1 sum: where it only has to be the same everywhere, not safe.
func sha1(_ d: [UInt8]) -> [UInt8] {
    var h: [UInt32] = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0]
    var m = d + [0x80]
    while m.count % 64 != 56 { m.append(0) }
    m += withUnsafeBytes(of: UInt64(d.count * 8).bigEndian, Array.init)
    func rot(_ v: UInt32, _ n: UInt32) -> UInt32 { v << n | v >> (32 - n) }
    for at in stride(from: 0, to: m.count, by: 64) {
        var w = (0..<16).map { i in (0..<4).reduce(UInt32(0)) { $0 << 8 | UInt32(m[at + i * 4 + $1]) } }
        for i in 16..<80 { w.append(rot(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1)) }
        var (a, b, c, e, f) = (h[0], h[1], h[2], h[3], h[4])
        for i in 0..<80 {
            let (x, k): (UInt32, UInt32) = i < 20 ? (b & c | ~b & e, 0x5A827999) : i < 40 ? (b ^ c ^ e, 0x6ED9EBA1) : i < 60 ? (b & c | b & e | c & e, 0x8F1BBCDC) : (b ^ c ^ e, 0xCA62C1D6)
            let next = rot(a, 5) &+ x &+ f &+ k &+ w[i]
            (f, e, c, b, a) = (e, c, rot(b, 30), a, next)
        }
        h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ e; h[4] = h[4] &+ f
    }
    return h.flatMap { withUnsafeBytes(of: $0.bigEndian, Array.init) }
}
