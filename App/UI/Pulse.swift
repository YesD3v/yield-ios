// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

/// Listens to what's really heard, once a frame for everything that moves with it, and only while something that does is on the screen.
@MainActor final class Pulse {
    static let shared = Pulse()
    private let spectrum = Spectrum(), samples = Samples(Spectrum.SIZE)
    private var last = 0.0
    // For Home's visualizer: 32 bands, how loud each has been lately, and the beat.
    private var level = [Float](repeating: 0, count: 32), loud = [Float](repeating: 0.08, count: 32)
    private var floor: Float = 0, still: Float = 9
    private(set) var beat: Float = 0, turn: Float = 0
    // For the small marks: 4 bands.
    private var low = [Float](repeating: 0, count: 4), top = [Float](repeating: 0.05, count: 4)
    private(set) var life: Float = 0, phase: Float = 0
    private static let GROUPS = [0, 3, 8, 16, 32]

    /// What it sounds like at one moment. Drawings are given this and not Pulse itself: SwiftUI draws again only when it's given something else.
    struct Moment {
        let turn: Float, phase: Float, life: Float, bands: [Float]
        fileprivate let much: [Float]
        /// How much there is of this part of the sound (0...31), compared with how much there's been lately.
        func reach(_ b: Float) -> Float {
            let i = Int(b).clamped(0, 31), j = min(i + 1, 31), a = much[i], c = much[j]
            return (0.06 + 0.94 * pow(max(a + (c - a) * (b - Float(Int(b))), 0), 1.6)).clamped(0, 1)
        }
        func band(_ i: Int) -> Float { bands[i] }
    }
    var now: Moment { Moment(turn: turn, phase: phase, life: life, bands: (0..<4).map(band), much: (0..<32).map { level[$0] / max(loud[$0], 0.01) }) }
    /// How strong each part of the sound is now, from the lows up (0...1).
    func band(_ i: Int) -> Float { pow((low[i] / max(top[i], 0.02)).clamped(0, 1), 1.3) * life }

    /// Called by whatever draws with it; however many do, it moves on once a frame.
    func step(_ date: Date) {
        let now = date.timeIntervalSinceReferenceDate
        if now <= last { return }
        let dt = Float(last == 0 ? 0.016 : (now - last).clamped(0.001, 0.1))
        last = now
        // (What another device plays isn't heard here. It moves gently, so it's seen that something's on.)
        let far = stage.isFar && stage.playing, live = far || stage.playing && Engine.shared.look(samples.p, Spectrum.SIZE)
        let raw: [Float]? = far ? (0..<32).map { b in let x = Float(b); return (0.5 * exp(-x / 14) + 0.12) * (1 + 0.5 * sin(Float(now.truncatingRemainder(dividingBy: 1000)) * (1.9 + 0.23 * x) + x * 1.7)) } : live ? Array(spectrum.of(samples.p, Ring.RATE)) : nil
        var bass: Float = 0
        for b in 0..<32 {
            let r = raw?[b] ?? 0
            level[b] += (r - level[b]) * (1 - exp(-dt * (r > level[b] ? 30 : 7)))
            loud[b] = max(level[b], 0.08, loud[b] * exp(-dt * 0.35))
            if b < 6 { bass += level[b] / 6 }
        }
        floor += (bass - floor) * (1 - exp(-dt * 1.5))
        let hit = live ? ((bass - floor) * 4.2).clamped(0, 1) : 0
        beat += (hit - beat) * (1 - exp(-dt * (hit > beat ? 40 : 7.5)))
        still = live ? 0 : still + dt
        // (Every wave drawn with it is back at its start after 20 turns, so it can go round without a jump.)
        if still < 1.6 { turn = (turn + dt * (0.9 + 2.6 * beat)).truncatingRemainder(dividingBy: 40 * .pi) }
        for g in 0..<4 {
            let (a, b) = (Pulse.GROUPS[g], Pulse.GROUPS[g + 1])
            var r: Float = 0
            if let raw { for i in a..<b { r += raw[i] } }
            r /= Float(b - a)
            low[g] += (r - low[g]) * (1 - exp(-dt * (r > low[g] ? 26 : 6)))
            top[g] = max(low[g], 0.05, top[g] * exp(-dt * 0.4))
        }
        life += ((live ? 1 : 0) - life) * (1 - exp(-dt * (live ? 6 : 3)))
        if life < 0.004, !live { life = 0 }
        phase = (phase + dt * (2.4 + 3 * band(1)) * life).truncatingRemainder(dividingBy: 40 * .pi)
    }
    var isMoving: Bool { stage.playing || stage.busy || life > 0 || still < 1.6 }
}

/// Draws with the music, as often as the screen does, and rests when nothing plays. (What's drawn is drawn beside the main thread,
/// `rendersAsynchronously`: there it would wait for the screen to take the picture before, and nothing could be scrolled or tapped meanwhile.)
struct Beating<C: View>: View {
    @ViewBuilder let content: (Pulse) -> C
    @State private var rest = false
    var body: some View {
        let on = stage.playing || stage.busy
        TimelineView(.animation(paused: rest || without("beat"))) { t in
            let _ = Pulse.shared.step(t.date)
            content(Pulse.shared)
        }
        .task(id: on) { if on { rest = false } else { try? await Task.sleep(for: .seconds(2.5)); if !Task.isCancelled { rest = true } } }
    }
}

/// Home's visualizer: what's heard flows out of the Play button and fades out on its way across the page, as swinging lines, bars, or dots. The lows are on the left.
struct Flow: View {
    @Environment(\.look) private var p
    var body: some View {
        let style = app.set.homeVisual, a = p.ink, b = p.light ? RGB(0xFF17171B) : RGB(0xFFF2F2F5)
        Beating { pulse in
            let now = pulse.now
            Canvas(rendersAsynchronously: true) { c, s in switch style { case "bars": Flow.bars(c, s, now, a, b); case "dots": Flow.dots(c, s, now, a, b); default: Flow.lines(c, s, now, a, b) } }
        }
        .accessibilityHidden(true)
    }

    /// It comes out of the button, and is gone at the other side.
    private static func seen(_ u: Float, _ w: Float) -> Float { let far: Float = u < 0.55 ? 1 : (1 - u) / 0.45; return min(u * w / 10, far).clamped(0, 1) }
    /// Between the bands around it, so nothing jumps from one to the next.
    private static func at(_ pulse: Pulse.Moment, _ b: Float) -> Float { let low = pulse.reach(max(b - 1, 0)), high = pulse.reach(b + 1); return (low + 2 * pulse.reach(b) + high) / 4 }

    private static func bars(_ c: GraphicsContext, _ s: CGSize, _ pulse: Pulse.Moment, _ a: RGB, _ b: RGB) {
        let w = Float(s.width), h = Float(s.height), turn = pulse.turn, step: Float = 9, n = Int(w / step)
        for i in 0..<max(n, 0) {
            let u = Float(i) / Float(n), x: Float = 8 + Float(i) * step, own: Float = sin(Float(i) * 1.9 + turn * 2)
            let v: Float = at(pulse, u * 29) * (0.72 + 0.28 * own), tall = max(h * 0.92 * v, 4)
            let bar = CGRect(x: CGFloat(x), y: CGFloat((h - tall) / 2), width: 4.6, height: CGFloat(tall))
            c.fill(Path(roundedRect: bar, cornerRadius: 2.3), with: .color(Color(a.mix(b, u * 0.6).fade(seen(x / w, w)))))
        }
    }

    private static func dots(_ c: GraphicsContext, _ s: CGSize, _ pulse: Pulse.Moment, _ a: RGB, _ b: RGB) {
        let w = Float(s.width), cy = Float(s.height) / 2, turn = pulse.turn, step: Float = 11, n = Int(w / step), rows = 4
        for i in 0..<max(n, 0) {
            let u = Float(i) / Float(n), x: Float = 12 + Float(i) * step, own: Float = sin(Float(i) * 1.3 - turn * 2)
            let v: Float = at(pulse, u * 29) * (0.75 + 0.25 * own) * (Float(rows) + 0.6), color = a.mix(b, u * 0.6), k = seen(x / w, w)
            for j in -rows...rows {
                let on: Float = (v - Float(abs(j)) + 0.6).clamped(0, 1), r = CGFloat(1.3 + 2.1 * on), y = CGFloat(cy + Float(j) * step)
                c.fill(Path(ellipseIn: CGRect(x: CGFloat(x) - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(Color(color.fade((0.13 + 0.87 * on) * k))))
            }
        }
    }

    private static func lines(_ c: GraphicsContext, _ s: CGSize, _ pulse: Pulse.Moment, _ a: RGB, _ b: RGB) {
        let w = Float(s.width), h = Float(s.height), cy = h / 2, turn = pulse.turn, n = Int(w / 3).clamped(8, 400)
        // How far it swings is the same for all four, but for a little.
        for k in stride(from: 3, through: 0, by: -1) {
            let f = Float(k), slow: Float = 2.1 - 0.25 * f, wide: Float = 46 + 17 * f, narrow: Float = 23 + 5 * f
            var line = Path()
            for i in 0...n {
                let u = Float(i) / Float(n), x = u * w, start = min(x / 90, 1), ease: Float = start * start * (3 - 2 * start)
                let long: Float = sin(x / wide - turn * slow + f * 1.3), short: Float = sin(x / narrow - turn * 3.1 + f * 2)
                let swing: Float = long * 0.74 + short * 0.26, reach: Float = h * 0.48 * at(pulse, u * 27 + f) * ease * (1 - 0.12 * f)
                let q = CGPoint(x: CGFloat(x), y: CGFloat(cy + swing * reach))
                if i == 0 { line.move(to: q) } else { line.addLine(to: q) }
            }
            let color = Color(k == 0 ? a : a.mix(b, 0.22 * f).fade(0.62 - 0.15 * f)), none = color.opacity(0)
            let fade = Gradient(stops: [.init(color: none, location: 0), .init(color: color, location: CGFloat(10 / w)), .init(color: color, location: 0.55), .init(color: none, location: 1)])
            c.stroke(line, with: .linearGradient(fade, startPoint: .zero, endPoint: CGPoint(x: s.width, y: 0)), style: StrokeStyle(lineWidth: k == 0 ? 3.2 : 2, lineCap: .round, lineJoin: .round))
        }
    }
}

/// The playing song in a list: a small waveform, a few bars, or the speaker, as Settings, Appearance says.
struct PlayingMark: View {
    var size: CGFloat = 18
    var color: Color?
    @Environment(\.look) private var p
    var body: some View {
        let ink = color ?? p.accent, style = app.set.playingMark
        Group {
            if style == "speaker" { Image(systemName: "speaker.wave.2.fill").font(.system(size: size * 0.72, weight: .semibold)).foregroundStyle(ink).symbolEffect(.variableColor.iterative, isActive: stage.playing) } else {
                Beating { pulse in let now = pulse.now; Canvas(rendersAsynchronously: true) { c, s in if style == "bars" { PlayingMark.bars(c, s, now, ink) } else { PlayingMark.wave(c, s, now, ink) } } }
            }
        }
        .frame(width: size, height: size).accessibilityLabel(t("Now playing"))
    }

    private static func bars(_ c: GraphicsContext, _ s: CGSize, _ pulse: Pulse.Moment, _ ink: Color) {
        let k = min(s.width, s.height), bw = k * 0.145, gap = k * 0.11, x0 = (s.width - 4 * bw - 3 * gap) / 2
        for i in 0..<4 {
            // A little of its own movement too, so they never stand in a row.
            let f = Float(i), own: Float = 0.5 + 0.5 * sin(pulse.phase * (1.3 + f * 0.7) + f), much: Float = 0.75 * pulse.band(i) + 0.25 * own * pulse.life
            let h = max(k * 0.84 * CGFloat((0.22 + 0.78 * much).clamped(0.22, 1)), bw)
            c.fill(Path(roundedRect: CGRect(x: x0 + CGFloat(i) * (bw + gap), y: (s.height - h) / 2, width: bw, height: h), cornerRadius: bw / 2), with: .color(ink))
        }
    }
    private static func wave(_ c: GraphicsContext, _ s: CGSize, _ pulse: Pulse.Moment, _ ink: Color) {
        let k = min(s.width, s.height)
        var line = Path()
        for i in 0...26 {
            let u = Float(i) / 26
            var y: Float = 0
            for j in 0..<4 {
                let f = Float(j), turn: Float = u * (1.1 + f * 0.9), swing: Float = sin(2 * Float.pi * turn + pulse.phase * (1 + f * 0.55) * 2)
                y += (0.18 + 0.82 * pulse.band(j)) * pulse.life * swing * 0.45
            }
            let taper: Float = pow(max(sin(Float.pi * u), 0), 0.8), up = CGFloat(y.clamped(-1, 1) * taper) * k * 0.335
            let q = CGPoint(x: s.width / 2 + (CGFloat(u) - 0.5) * k * 0.92, y: s.height / 2 + up)
            if i == 0 { line.move(to: q) } else { line.addLine(to: q) }
        }
        c.stroke(line, with: .color(ink), style: StrokeStyle(lineWidth: k * 0.095, lineCap: .round, lineJoin: .round))
    }
}

/// Over the cover of what plays now.
struct Playing: View {
    var size: CGFloat = 22
    @Environment(\.look) private var p
    var body: some View { Color.black.opacity(0.5).overlay { PlayingMark(size: size, color: p.light ? .white : p.accent) } }
}

// MARK: - what's behind everything

/// Behind the pages: the cover's own colors, flowing slowly into each other, in Liquid glass; in Halftone one soft wash in the accent color,
/// fading down the page. `player`: behind the player, where it's always dark and fills the whole screen.
struct Backdrop: View {
    var player = false
    /// While it's covered it doesn't move.
    var still = false
    @Environment(\.look) private var p

    var body: some View {
        let s = app.set
        Group {
            if without("mesh") { Color.clear } else if s.halftone { Wash(player: player) } else if s.backdropMode == "color" { twoColors(s) } else { Living(player: player, still: still || !s.backdropMotion) }
        }
        .background(p.window).ignoresSafeArea().accessibilityHidden(true)
    }

    private func twoColors(_ s: Settings) -> some View {
        let x = RGB(s.backdropColor1) ?? .black, y = RGB(s.backdropColor2) ?? .black, light = p.light, d = (100 - s.backdropBrightness) / 100
        return LinearGradient(colors: light ? [Color(x.mix(.white, 0.58)), Color(y.mix(.white, 0.74))] : [Color(x), Color(y)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay { light ? Color(RGB(0xFFFCFCFE)).opacity(0.25 * (1 - d)) : Color.black.opacity(0.4 * d) }
    }
}

/// The cover's colors at nine places, wandering. All of it is drawn into one small picture, and that's enlarged: it's soft anyway, and whatever
/// moves in front of it makes the phone lay everything over each other again, so one plain picture there is a lot less work than four as large
/// as the screen.
private struct Living: View {
    let player: Bool, still: Bool
    @Environment(\.look) private var p
    @Environment(\.scenePhase) private var phase
    private static let SMALL: CGFloat = 8

    var body: some View {
        // (A little larger than the place it's for: its own edge gets soft too when it's enlarged, and that mustn't be seen.)
        GeometryReader { g in
            small.frame(width: g.size.width / Living.SMALL + 2, height: g.size.height / Living.SMALL + 2).background(p.window).drawingGroup(opaque: true)
                .scaleEffect(Living.SMALL, anchor: .topLeading).offset(x: -Living.SMALL, y: -Living.SMALL)
        }
    }

    private var small: some View {
        let s = app.set, m = app.mood, light = p.light && !player, tint = s.backdropTint / 100, bright = s.backdropBrightness
        let nine: [Color] = (m?.nine ?? Array(repeating: RGB(0xFF1C1C21), count: 9).enumerated().map { $1.mix(.white, Float(8 - $0) * 0.006) }).map { Color($0) }
        // (From one step to the next no place changes by more than a shade, so more of them couldn't be seen. But each one makes the phone work out
        // all the glass in front of it again.)
        return TimelineView(.animation(minimumInterval: 1 / 12, paused: still || phase != .active || without("motion"))) { t in
            MeshGradient(width: 3, height: 3, points: Living.points(still ? 0 : t.date.timeIntervalSinceReferenceDate), colors: nine, smoothsColors: true)
        }
        .overlay { if let m { LinearGradient(colors: [m.a, m.c, m.b].map { Color($0).opacity(tint * 0.8) }, startPoint: .topLeading, endPoint: .bottomTrailing) } }
        // Words stand right on it here: a white cover is taken back until they can be read.
        .overlay { if let m, !light, m.glare > 0.01 { Color.black.opacity(0.36 * Double(m.glare)) } }
        .overlay {
            if light { Color(RGB(0xFFFCFCFE)).opacity((0.6 + (bright - 50) / 50 * 0.3).clamped(0.3, 0.9)) } else {
                let d = ((100 - bright) / 50).clamped(0, 1)
                LinearGradient(colors: [0.05, 0.14, 0.36].map { Color.black.opacity($0 * d) }, startPoint: .top, endPoint: .bottom)
                if bright < 50 { Color.black.opacity((50 - bright) / 50 * 0.65) }
            }
        }
        .animation(.easeInOut(duration: 0.9), value: app.moodOf)
    }

    /// The corners stay, the others drift, each at its own pace.
    private static func points(_ t: Double) -> [SIMD2<Float>] {
        func go(_ a: Double, _ b: Double, _ far: Double) -> Float { Float(sin(t * a + b) * far) }
        return [[0, 0], [0.5 + go(0.11, 0, 0.16), 0], [1, 0], [0, 0.5 + go(0.083, 1, 0.16)], [0.5 + go(0.13, 2, 0.2), 0.5 + go(0.097, 3, 0.2)], [1, 0.5 + go(0.107, 4, 0.16)], [0, 1], [0.5 + go(0.091, 5, 0.16), 1], [1, 1]]
    }
}

/// Halftone's: dots in the accent color, large at the top and gone further down.
private struct Wash: View {
    let player: Bool
    @Environment(\.look) private var p
    var body: some View {
        let a = p.ink, light = p.light && !player, m = app.mood
        let h = hslOf(a), base = light ? hsl(h.h, min(h.s * 0.68, 1), 0.86) : hsl(h.h, (h.s * 0.4).clamped(0, 0.42), 0.27)
        ZStack {
            LinearGradient(stops: [.init(color: Color(base).opacity(player ? 0.9 : 0.8), location: 0), .init(color: Color(base).opacity(0), location: player ? 0.95 : 0.62)], startPoint: .top, endPoint: .bottom)
            Canvas { c, s in Wash.dots(c, s, player, a, light, m) }
        }
        .animation(.easeInOut(duration: 0.8), value: app.moodOf)
    }

    private static func dots(_ c: GraphicsContext, _ s: CGSize, _ player: Bool, _ ink: RGB, _ light: Bool, _ m: Mood?) {
        let step: CGFloat = 13, part: CGFloat = player ? 0.8 : 0.5, rows = max(Int(s.height * part / step), 1), columns = Int(s.width / step) + 1
        for y in 0...rows {
            let v = Float(y) / Float(rows), less: Float = (1 - v) * (1 - v), shift: CGFloat = y % 2 == 0 ? 0 : step / 2, cy = CGFloat(y) * step
            let strong: Float = light ? 0.16 : 0.13, color = Color(ink.fade(strong * (1 - v * 0.5)))
            for x in 0...columns {
                let u = Float(x) / Float(columns), dx: Float = u - 0.72, dy: Float = v - 0.1
                // As bright as the cover is there.
                let place = min(Int(v * 3), 2) * 3 + min(Int(u * 3), 2), bright: Float = m.map { $0.nine[place].light } ?? 0.3
                let near: Float = max(1 - (dx * dx + dy * dy).squareRoot(), 0), r = CGFloat((0.8 + 3.4 * near * (0.35 + bright)) * less)
                if r > 0.25 { c.fill(Path(ellipseIn: CGRect(x: CGFloat(x) * step + shift - r, y: cy - r, width: 2 * r, height: 2 * r)), with: .color(color)) }
            }
        }
    }
}
