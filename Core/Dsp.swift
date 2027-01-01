// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// What's done to the sound: speed and pitch, the same loudness for every song, the equalizer, a room, 8D and the limiter.
struct Fx: Hashable, Sendable {
    var speed = 1.0, semitones = 0.0
    /// The pitch goes along with the speed, like a record.
    var pitchFollows = false
    var reverb = 0.0
    /// 0 a room, 1 a hall, 2 space.
    var room = 1
    var orbit = false, orbitSeconds = 10.0
    var eqOn = false, eq = [Double](repeating: 0, count: 5)
    var level = false, levelTarget = -14.0
    var pitch: Double { pow(2, semitones / 12) * (pitchFollows ? speed : 1) }
    var eqWorks: Bool { eqOn && eq.contains { abs($0) > 0.01 } }
    func mayPeak(_ leveled: Bool) -> Bool { level && leveled || reverb > 0 || orbit || eqWorks }
}

let BANDS: [Double] = [60, 230, 910, 3600, 14000]

/// Samples in memory of their own: the thread that makes the sound never waits for Swift to count references.
final class Samples {
    private(set) var p: UnsafeMutablePointer<Float>
    private(set) var count: Int
    init(_ n: Int, _ v: Float = 0) { count = max(n, 1); p = .allocate(capacity: count); p.initialize(repeating: v, count: count) }
    deinit { p.deallocate() }
    @inline(__always) subscript(i: Int) -> Float { get { p[i] } set { p[i] = newValue } }
    func clear(_ v: Float = 0) { p.update(repeating: v, count: count) }
    /// Bigger, with what's in it from `from` up to `to` at its start.
    func grow(_ n: Int, _ from: Int, _ to: Int) {
        let new = UnsafeMutablePointer<Float>.allocate(capacity: n)
        new.initialize(repeating: 0, count: n)
        if to > from { new.update(from: p + from, count: to - from) }
        p.deallocate()
        p = new
        count = n
    }
}

/// Stereo frames waiting in line.
final class FrameLine {
    private(set) var data = Samples(1 << 15)
    private var start = 0, end = 0
    var frames: Int { (end - start) / 2 }
    @inline(__always) func at(_ i: Int, _ c: Int) -> Float { data.p[start + i * 2 + c] }
    /// Room for this many more samples; where they go.
    func grow(_ n: Int) -> UnsafeMutablePointer<Float> {
        if end + n > data.count {
            let have = end - start
            if have + n > data.count { data.grow(max(data.count * 2, have + n), start, end) } else if have > 0 { memmove(data.p, data.p + start, have * 4) }
            start = 0; end = have
        }
        return data.p + end
    }
    func grown(_ n: Int) { end += n }
    @inline(__always) func push(_ l: Float, _ r: Float) { let d = grow(2); d[0] = l; d[1] = r; end += 2 }
    func take(_ out: UnsafeMutablePointer<Float>, _ samples: Int) -> Int { let n = min(samples, end - start); if n > 0 { out.update(from: data.p + start, count: n); start += n }; return max(n, 0) }
    func drop(_ n: Int) { start = min(start + n * 2, end) }
    func clear() { start = 0; end = 0 }
}

/// The sound is cut into short overlapping pieces, laid out closer together or further apart (each one taken from where it best continues the
/// last, so there are no clicks), then resampled for the pitch.
final class Stretch {
    private let overlap: Int, seek: Int, sequence: Int
    private let input = FrameLine(), mid = FrameLine()
    private let tail: Samples
    private var hasTail = false, active = false, skip = 0.0, readAt = 0.0

    init(_ rate: Int) { overlap = rate / 100; seek = rate * 16 / 1000; sequence = rate * 60 / 1000; tail = Samples(overlap * 2) }

    func reset() { input.clear(); mid.clear(); hasTail = false; active = false; skip = 0; readAt = 0 }

    /// Frames of the song that were read but not handed on yet, so positions stay exact.
    func held(_ speed: Double, _ pitch: Double) -> Double { active ? Double(input.frames) + Double(mid.frames) * speed / pitch : 0 }

    /// Fills `out` from `from`; how many samples there were. `over`: nothing comes after what's in there, so what's too short for another piece goes out as it is.
    func read(_ out: UnsafeMutablePointer<Float>, _ want: Int, _ speed: Double, _ pitch: Double, _ from: FrameLine, over: Bool = false) -> Int {
        let wanted = abs(speed - 1) > 0.001 || abs(pitch - 1) > 0.001
        if wanted { active = true } else if !active || input.frames == 0 && mid.frames <= 1 { reset(); return from.take(out, want) }
        var done = 0
        while done < want {
            done += resample(out + done, want - done, pitch)
            if done >= want { break }
            if !wanted {
                if input.frames > 0 { drain(); continue }
                reset()
                done += from.take(out + done, want - done)
                break
            }
            if !piece(speed / pitch, from) {
                if !over || input.frames == 0 && from.frames == 0 { break }
                let n = from.frames * 2
                if n > 0 { let d = input.grow(n); _ = from.take(d, n); input.grown(n) }
                drain()
            }
        }
        return done
    }

    private func piece(_ tempo: Double, _ from: FrameLine) -> Bool {
        let hop = sequence - overlap, need = seek + sequence + overlap, step = Int(Double(hop) * tempo), aim = max(need, step + 1)
        if input.frames < aim { let n = min(aim - input.frames, from.frames) * 2; let d = input.grow(n); _ = from.take(d, n); input.grown(n) }
        if input.frames < need || input.frames < aim && from.frames == 0 && input.frames < step { return false } // the rest isn't here yet
        let at = hasTail ? bestStart() : 0
        for i in 0..<hop {
            let l = input.at(at + i, 0), r = input.at(at + i, 1)
            if hasTail, i < overlap { let m = (Float(i) + 0.5) / Float(overlap); mid.push(tail[i * 2] * (1 - m) + l * m, tail[i * 2 + 1] * (1 - m) + r * m) } else { mid.push(l, r) }
        }
        for i in 0..<overlap { tail[i * 2] = input.at(at + hop + i, 0); tail[i * 2 + 1] = input.at(at + hop + i, 1) }
        hasTail = true
        skip += Double(hop) * tempo
        let whole = Int(skip)
        skip -= Double(whole)
        input.drop(whole)
        return true
    }

    /// What's left goes out as it is.
    private func drain() {
        for i in 0..<input.frames {
            let l = input.at(i, 0), r = input.at(i, 1)
            if hasTail, i < overlap { let m = (Float(i) + 0.5) / Float(overlap); mid.push(tail[i * 2] * (1 - m) + l * m, tail[i * 2 + 1] * (1 - m) + r * m) } else { mid.push(l, r) }
        }
        input.clear()
        hasTail = false
    }

    private func search(_ from: Int, _ to: Int, _ step: Int, _ every: Int) -> Int {
        var best = from, top = -Double.infinity, s = from
        while s <= to {
            var dot = 0.0, power = 1e-6, i = 0
            while i < overlap {
                let a = Double(tail[i * 2] + tail[i * 2 + 1]), b = Double(input.at(s + i, 0) + input.at(s + i, 1))
                dot += a * b; power += b * b
                i += every
            }
            let score = dot / power.squareRoot()
            if score > top { best = s; top = score }
            s += step
        }
        return best
    }
    private func bestStart() -> Int { let near = search(0, seek, 8, 4); return search(max(near - 8, 0), min(near + 8, seek), 1, 2) }

    private func resample(_ out: UnsafeMutablePointer<Float>, _ want: Int, _ step: Double) -> Int {
        let have = mid.frames
        if abs(step - 1) < 0.0001, readAt == 0 { return mid.take(out, want) }
        var o = 0
        while o < want {
            let i = Int(readAt)
            if i + 2 >= have { break }
            let t = Float(readAt - Double(i))
            for c in 0...1 {
                let a = mid.at(max(i - 1, 0), c), b = mid.at(i, c), d = mid.at(i + 1, c), e = mid.at(i + 2, c)
                let q = 2 * a - 5 * b + 4 * d - e, k = 3 * (b - d) + e - a
                out[o + c] = b + 0.5 * t * (d - a + t * (q + t * k))
            }
            o += 2
            readAt += step
        }
        // All but the sample before the next one: the curve needs it.
        let used = min(max(Int(readAt) - 1, 0), have)
        mid.drop(used)
        readAt -= Double(used)
        return o
    }
}

/// The five numbers of a filter.
private struct Biquad {
    let b0: Double, b1: Double, b2: Double, a1: Double, a2: Double
    static func of(_ band: Int, _ rate: Double, _ db: Double) -> Biquad {
        let w = 2 * Double.pi * min(BANDS[band], rate * 0.45) / rate, sn = sin(w), cs = cos(w), g = pow(10, db / 40)
        if band == 0 || band == 4 {
            let alpha = sn / 2 * ((g + 1 / g) * (1 / 0.8 - 1) + 2).squareRoot(), root = 2 * g.squareRoot() * alpha, s: Double = band == 0 ? 1 : -1
            let up = g + 1, dn = g - 1, a0 = up + s * dn * cs + root
            let b0 = g * (up - s * dn * cs + root) / a0, b1 = s * 2 * g * (dn - s * up * cs) / a0, b2 = g * (up - s * dn * cs - root) / a0
            return Biquad(b0: b0, b1: b1, b2: b2, a1: s * -2 * (dn + s * up * cs) / a0, a2: (up + s * dn * cs - root) / a0)
        }
        let alpha = sn / 2, a0 = 1 + alpha / g
        return Biquad(b0: (1 + alpha * g) / a0, b1: -2 * cs / a0, b2: (1 - alpha * g) / a0, a1: -2 * cs / a0, a2: (1 - alpha / g) / a0)
    }
}

/// The equalizer's five filters, one after the other, for both sides. A new curve goes on with what they remember, so nothing clicks.
private final class Bands {
    // Each one's five numbers, and the four each side of it remembers. (In plain memory: from an array of filters, Swift 6.2 makes code that
    // the rest of the compiler refuses.)
    private let c = UnsafeMutablePointer<Double>.allocate(capacity: 25), m = UnsafeMutablePointer<Double>.allocate(capacity: 40)
    init() { c.initialize(repeating: 0, count: 25); m.initialize(repeating: 0, count: 40) }
    deinit { c.deallocate(); m.deallocate() }

    func set(_ gains: [Double], _ rate: Double) { for k in 0..<5 { let q = Biquad.of(k, rate, gains[k]), p = c + 5 * k; p[0] = q.b0; p[1] = q.b1; p[2] = q.b2; p[3] = q.a1; p[4] = q.a2 } }
    func forget() { m.update(repeating: 0, count: 40) }

    func run(_ f: UnsafeMutablePointer<Float>, _ n: Int, _ loud: Float) {
        for side in 0...1 {
            let first = m + 20 * side
            var i = side
            while i < n {
                var v = Double(f[i]), p = c, s = first
                for _ in 0..<5 {
                    let ahead: Double = p[0] * v + p[1] * s[0] + p[2] * s[1], back: Double = p[3] * s[2] + p[4] * s[3], y = ahead - back
                    s[1] = s[0]; s[0] = v; s[3] = s[2]; s[2] = y
                    v = y; p += 5; s += 4
                }
                f[i] = Float(v) * loud
                i += 2
            }
        }
    }
}

/// How loud the equalizer makes a pitch, in dB (for drawing its curve).
func eqResponse(_ gains: [Double], _ hz: Double) -> Double {
    let rate = 48000.0, w = 2 * Double.pi * hz / rate
    func part(_ c0: Double, _ c1: Double, _ c2: Double) -> Double { let re = c0 + c1 * cos(w) + c2 * cos(2 * w), im = c1 * sin(w) + c2 * sin(2 * w); return re * re + im * im }
    return (0..<5).reduce(0) { let q = Biquad.of($1, rate, gains[$1]); return $0 + 10 * log10(part(q.b0, q.b1, q.b2) / part(1, q.a1, q.a2)) }
}

private final class Room {
    private static let loopMs = [37.3, 41.9, 46.7, 53.1, 59.9, 67.3, 74.1, 82.7], smearMs = [4.7, 7.9, 5.3, 8.9]
    let kind: Int
    var wet: Float
    private let length: [Int], smear: [Int], loops: [Samples], smears: [Samples], wait: [Samples], first: Int, decay: [Float], soft: Float
    private let dull = Samples(8), low = Samples(2), o = Samples(8)
    private var at = 1 << 20, sway = 0.0
    private let ease: Float, cut: Float, step: Double

    init(_ kind: Int, _ rate: Double, _ wet: Float) {
        self.kind = kind
        self.wet = wet
        // size, seconds until the echoes are gone, how dull the walls are, and until the first echo
        let shape = kind == 0 ? [0.55, 0.9, 0.42, 0.006] : kind == 2 ? [1.6, 6.0, 0.62, 0.032] : [1.0, 2.6, 0.52, 0.018]
        func line(_ n: Double) -> Samples { var s = 1; while s < Int(n) { s <<= 1 }; return Samples(s) }
        let length = Room.loopMs.map { Int($0 * shape[0] * rate / 1000) | 1 }
        self.length = length
        loops = Room.loopMs.map { line($0 * shape[0] * rate / 1000 + 64) }
        smears = Room.smearMs.map { line($0 * rate / 1000 + 8) }
        smear = Room.smearMs.map { Int($0 * rate / 1000) | 1 }
        wait = [line(rate / 20), line(rate / 20)]
        first = Int(shape[3] * rate)
        decay = length.map { Float(pow(10, -3 * Double($0) / rate / shape[1])) }
        soft = Float(1 - shape[2])
        ease = Float(1 - exp(-1 / (rate * 0.12)))
        cut = Float(1 - exp(-2 * Double.pi * 130 / rate)) // the bass stays out of it, or it turns to mud
        step = 2 * .pi * 0.7 / rate
    }

    private func spread(_ k: Int, _ x: Float) -> Float {
        let l = smears[k].p, m = smears[k].count - 1, y = l[(at - smear[k]) & m] - 0.62 * x
        l[at & m] = x + 0.62 * y
        return y
    }

    func run(_ f: UnsafeMutablePointer<Float>, _ n: Int, _ to: Float) {
        let mask = wait[0].count - 1
        var i = 0
        while i < n {
            wet += (to - wet) * ease
            for c in 0...1 { low[c] += (f[i + c] - low[c]) * cut; wait[c][at & mask] = f[i + c] - low[c] }
            let back = (at - first) & mask
            let a = spread(1, spread(0, wait[0][back])), b = spread(3, spread(2, wait[1][back]))
            // Two of the loops sway by a hair, so the echoes never ring at one note.
            sway += step
            let sw = Float(sin(sway) * 6 + 7)
            var sum: Float = 0
            for k in 0..<8 {
                let l = loops[k].p, m = loops[k].count - 1
                let heard: Float
                if k == 2 || k == 5 {
                    let far = Float(length[k]) + (k == 2 ? sw : 14 - sw), whole = Int(far), t = far - Float(whole)
                    heard = l[(at - whole) & m] * (1 - t) + l[(at - whole - 1) & m] * t
                } else { heard = l[(at - length[k]) & m] }
                dull[k] += (heard - dull[k]) * soft
                o[k] = dull[k] * decay[k]
                sum += o[k]
            }
            sum *= 0.25
            for k in 0..<8 { loops[k][at & (loops[k].count - 1)] = (k % 2 == 0 ? a : b) * 0.5 + o[k] - sum }
            let dry = 1 - wet * 0.35
            let left = (o[0] - o[2] + o[4] - o[6]) * 0.9 + o[1] * 0.25, right = (o[1] - o[3] + o[5] - o[7]) * 0.9 + o[0] * 0.25
            f[i] = f[i] * dry + left * wet * 1.5
            f[i + 1] = f[i + 1] * dry + right * wet * 1.5
            at += 1
            i += 2
        }
        sway = sway.truncatingRemainder(dividingBy: 2 * .pi)
    }
}

/// The music circles the listener's head. The bass stays in the middle, where it's felt rather than placed.
private final class Orbit {
    private let rate: Double, delay = Samples(256), dull = Samples(2), glide: Float, bass: Float
    private var at = 0, angle = 0.0, low: Float = 0
    var amount: Float = 0
    init(_ rate: Double) { self.rate = rate; glide = 1 / (Float(rate) * 0.6); bass = Float(1 - exp(-2 * Double.pi * 140 / rate)) }

    func run(_ f: UnsafeMutablePointer<Float>, _ n: Int, _ on: Bool, _ seconds: Double) {
        let step = 2 * Double.pi / (max(seconds, 1) * rate)
        var i = 0
        while i < n {
            amount = (amount + (on ? glide : -glide)).clamped(0, 1)
            let mid = (f[i] + f[i + 1]) * 0.5, side = (f[i] - f[i + 1]) * 0.5
            low += (mid - low) * bass
            let moving = mid - low
            delay[at] = moving
            let pan = Float(sin(angle)), front = Float(cos(angle))
            angle = (angle + step).truncatingRemainder(dividingBy: 2 * .pi)
            let late = 0.00062 * Float(rate) * abs(pan), w = Int(late), t = late - Float(w)
            let a = delay[(at + 256 - w) & 255], b = delay[(at + 255 - w) & 255], far = a + (b - a) * t
            let place = (Double(pan) * 0.86 + 1) * .pi / 4
            let shade = 0.55 + 0.45 * (front + 0.6).clamped(0, 1) // behind the head, highs are shaded
            for c in 0...1 {
                let ear = (pan < 0) == (c == 0) ? moving : far
                dull[c] += (ear - dull[c]) * shade
                let turned = dull[c] * Float(c == 0 ? cos(place) : sin(place)) * 1.36
                let out = low + turned + (c == 0 ? side : -side) * 0.35
                f[i + c] += (out * 0.92 - f[i + c]) * amount
            }
            at = (at + 1) & 255
            i += 2
        }
    }
}

/// Keeps the loudest moments under full scale without being heard: it looks 3 ms ahead and lets go slowly.
private final class Limiter {
    private let ahead: Int, line: Samples, steps: Samples, want: Samples, release: Float
    // What's coming, lowest first, in a ring.
    private var whenAt: [Int]
    private var head = 0, size = 0, at = 0, now = 0, held: Float = 1, sum: Double
    init(_ rate: Double) {
        ahead = Int(rate * 0.003)
        line = Samples(ahead * 2); steps = Samples(ahead, 1); want = Samples(ahead + 2); whenAt = .init(repeating: 0, count: ahead + 2)
        sum = Double(ahead)
        release = Float(1 - exp(-1 / (rate * 0.12)))
    }

    func run(_ f: UnsafeMutablePointer<Float>, _ n: Int, _ on: Bool) {
        let m = want.count
        var i = 0
        whenAt.withUnsafeMutableBufferPointer { whenAt in
            while i < n {
                let peak = max(abs(f[i]), abs(f[i + 1])), w: Float = on && peak > 0.985 ? 0.985 / peak : 1
                while size > 0, want[(head + size - 1) % m] >= w { size -= 1 }
                whenAt[(head + size) % m] = now
                want[(head + size) % m] = w
                size += 1
                if whenAt[head] + ahead <= now { head = (head + 1) % m; size -= 1 }
                let low = size > 0 ? want[head] : 1
                held = low < held ? low : min(held + (low - held) * release + 1e-7, 1)
                sum += Double(held - steps[at])
                steps[at] = held
                var gain = Float(sum / Double(ahead))
                if gain > 0.99999 { gain = 1 }
                let next = at + 1 == ahead ? 0 : at + 1
                line[at * 2] = f[i]; line[at * 2 + 1] = f[i + 1]
                f[i] = line[next * 2] * gain; f[i + 1] = line[next * 2 + 1] * gain
                at = next
                now += 1
                i += 2
            }
        }
    }
}

/// Everything after speed and pitch, in order.
final class Chain {
    private let rate: Double, orbit: Orbit, limiter: Limiter, ease: Float
    private let bands = Bands()
    private var gain = Float.nan, eq: [Double]?, headroom: Float = 1, room: Room?
    init(_ rate: Double) { self.rate = rate; orbit = Orbit(rate); limiter = Limiter(rate); ease = Float(1 - exp(-1 / (rate * 0.5))) }

    func run(_ f: UnsafeMutablePointer<Float>, _ n: Int, _ fx: Fx, _ lufs: Double?) {
        // The same loudness: a song that isn't known yet starts as it is and glides to its place.
        let to = Float(pow(10, (lufs != nil && fx.level ? (fx.levelTarget - lufs!).clamped(-24, 9) : 0) / 20))
        if gain.isNaN { gain = to }
        if gain != to || to != 1 {
            var i = 0
            while i < n { gain += (to - gain) * ease; f[i] *= gain; f[i + 1] *= gain; i += 2 }
            if abs(gain - to) < 0.0005 { gain = to }
        }
        if fx.eqWorks {
            if eq != fx.eq {
                if eq == nil { bands.forget() }
                bands.set(fx.eq, rate)
                headroom = Float(pow(10, -max(fx.eq.max() ?? 0, 0) * 0.5 / 20))
                eq = fx.eq
            }
            bands.run(f, n, headroom)
        } else { eq = nil }
        if fx.reverb > 0 || room != nil {
            if room?.kind != fx.room { room = Room(fx.room, rate, room?.wet ?? 0) }
            room!.run(f, n, Float(fx.reverb))
            if fx.reverb <= 0, room!.wet < 0.0005 { room = nil }
        }
        if fx.orbit || orbit.amount > 0 { orbit.run(f, n, fx.orbit, fx.orbitSeconds) }
        limiter.run(f, n, fx.mayPeak(lufs != nil))
    }
}

/// The levels of what's heard right now, low to high (0...1), from the last 2048 samples.
final class Spectrum {
    static let SIZE = 2048
    private let bands: Int, re = Samples(SIZE), im = Samples(SIZE), window: [Float], turn: [Int], cs: [Float], sn: [Float]
    private(set) var out: [Float]
    init(_ bands: Int = 32) {
        let n = Spectrum.SIZE
        self.bands = bands
        window = (0..<n).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(n - 1))) }
        turn = (0..<n).map { i in (0..<11).reduce(0) { $0 << 1 | (i >> $1 & 1) } }
        cs = (0..<(n / 2)).map { Float(cos(-2 * Double.pi * Double($0) / Double(n))) }
        sn = (0..<(n / 2)).map { Float(sin(-2 * Double.pi * Double($0) / Double(n))) }
        out = .init(repeating: 0, count: bands)
    }

    @discardableResult func of(_ samples: UnsafePointer<Float>, _ rate: Double) -> [Float] {
        let size = Spectrum.SIZE, re = re.p, im = im.p
        for i in 0..<size { re[turn[i]] = samples[i] * window[i]; im[i] = 0 }
        var span = 2
        while span <= size {
            let half = span / 2, jump = size / span
            for k in 0..<half {
                let c = cs[k * jump], s = sn[k * jump]
                var i = k
                while i < size {
                    let j = i + half, r = re[j] * c - im[j] * s, m = re[j] * s + im[j] * c
                    re[j] = re[i] - r; im[j] = im[i] - m
                    re[i] += r; im[i] += m
                    i += span
                }
            }
            span *= 2
        }
        let lo = 40.0, hi = min(16000, rate / 2)
        for b in 0..<bands {
            func edge(_ k: Double) -> Int { Int(lo * pow(hi / lo, k / Double(bands)) * Double(size) / rate) }
            let from = max(edge(Double(b)), 1), to = min(max(edge(Double(b) + 1), from + 1), size / 2)
            var peak: Float = 0
            for i in from..<max(to, from + 1) where i < size / 2 { peak = max(peak, re[i] * re[i] + im[i] * im[i]) }
            // Highs carry less energy: tilted, so it isn't all bass.
            let db = 20 * log10(Double(peak).squareRoot() / Double(size) * 4 + 1e-9) + 12 * Double(b) / Double(bands)
            out[b] = Float(((db + 62) / 54).clamped(0, 1))
        }
        return out
    }
}
