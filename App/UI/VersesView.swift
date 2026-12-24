// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

/// How long the lines take to their new places, and how far down the one that's sung stands.
private let JUMP = 0.78
private let ANCHOR = UnitPoint(x: 0, y: 0.2)

/// The song's lyrics, lit as they're sung; the lines around it are out of focus. A tap on one goes there.
struct VersesView: View {
    /// How much of its lower end is under the buttons.
    let low: CGFloat
    /// The buttons may come, or go.
    let bars: (Bool) -> Void
    @State private var at = ScrollPosition(idType: Int.self)
    /// The line that's being sung (-1: none), and the one that's at its place.
    @State private var active = -1
    @State private var focus = -1
    /// Scrolled by hand: it stays there for a moment.
    @State private var held = false
    /// The finger is on it, or it still rolls on from that.
    @State private var rolls = false
    @State private var jump = (number: 0, by: CGFloat(0))
    @State private var tall = Heights()
    @State private var last: CGFloat = 0
    @Environment(\.look) private var p

    private final class Heights { var all: [Int: CGFloat] = [:] }
    private var now: Double { (app.scrub ?? deck.position) - verses.shift }

    var body: some View {
        let lines = verses.lines, notes = verses.translated, look = app.set.lyrics, synced = lines.contains { $0.time != nil }
        ZStack {
            if lines.isEmpty {
                if verses.busy { Waiting().padding(.leading, 28).padding(.top, 110).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).transition(.opacity) } else {
                    Group { if app.cutOff, !deck.playing { Image(systemName: "wifi.slash").font(.system(size: 60, weight: .semibold)) } else { Text("\(t("No"))\n\(t("lyrics"))").font(type(56, 800, wide: 1.1)).multilineTextAlignment(.center) } }.foregroundStyle(p.text.opacity(0.18)).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, low).contentShape(.rect).onTapGesture { bars(true) }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(lines.indices, id: \.self) { i in
                            VerseRow(line: lines[i], note: notes[safe: i] ?? "", on: active == i, away: focus < 0 ? min(i, 5) : min(abs(i - focus), 9), focused: focus >= 0, synced: synced, held: held, look: look)
                                .equatable()
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall.all[i] = $0 }
                                // Each line sets off a little later than the one before it.
                                .keyframeAnimator(initialValue: CGFloat(0), trigger: jump.number) { v, y in v.offset(y: y) } keyframes: { _ in
                                    let rank = CGFloat(jump.by > 0 ? min(max(i - focus, 0), 6) : min(max(focus - i, 0), 6)), far = jump.by * min(rank * 0.13, 0.6)
                                    CubicKeyframe(far, duration: 0.16)
                                    SpringKeyframe(0, duration: 0.7, spring: Spring(duration: 0.5, bounce: 0.12))
                                }
                                .contentShape(.rect).onTapGesture { if let time = lines[i].time { deck.seek(max(time + verses.shift, 0)); release() } else { bars(true) } }.id(i)
                        }
                    }
                    .scrollTargetLayout().frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 26)
                    .padding(.top, synced ? 130 : 24).padding(.bottom, low + 260)
                }
                .scrollPosition($at, anchor: ANCHOR).scrollIndicators(.hidden).id(deck.current?.key ?? "").transition(.opacity)
                .onScrollPhaseChange { _, phase, c in
                    if phase == .interacting { held = true; last = c.geometry.contentOffset.y }
                    if phase == .decelerating, held { bars(c.geometry.contentOffset.y < last) }
                    rolls = phase == .interacting || phase == .decelerating || phase == .tracking
                }
                .task(id: "\(held) \(rolls)") {
                    guard held, !rolls, synced else { return }
                    try? await Task.sleep(for: .seconds(2.2))
                    if !Task.isCancelled { release() }
                }
                .background { if synced { Follower(lines: lines, active: active, focus: focus) { place($0, $1) } } }
            }
        }
        .animation(.smooth(duration: 0.4), value: lines.isEmpty)
        // They come up out of nothing at both ends.
        .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 36); Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 90); Color.clear.frame(height: max(low - 40, 0)) } }
        .onChange(of: lines) { active = -1; focus = -1; held = false; tall.all = [:] }
        .onAppear { let (a, f) = Follower.find(lines, now); active = a; focus = f; if f >= 0 { at.scrollTo(id: f, anchor: ANCHOR) } }
    }

    /// Back to what's being sung.
    private func release() { withAnimation(.smooth(duration: 0.8)) { held = false; if focus >= 0 { at.scrollTo(id: focus, anchor: ANCHOR) } } }

    private func place(_ a: Int, _ f: Int) {
        if a != active { active = a }
        guard f != focus else { return }
        let was = focus
        focus = f
        if held || f < 0 { return }
        let near = was >= 0 && abs(f - was) < 12, (lo, hi) = (min(f, max(was, 0)), max(f, max(was, 0)))
        if near, app.scrub == nil { jump = (jump.number + 1, (lo..<hi).reduce(0) { $0 + (tall.all[$1] ?? 60) } * (f > was ? 1 : -1)) }
        withAnimation(app.scrub != nil ? .smooth(duration: 0.25) : .spring(duration: JUMP, bounce: 0.08)) { at.scrollTo(id: f, anchor: ANCHOR) }
    }
}

/// Looks which line it is, often enough that nobody notices it's looking.
private struct Follower: View {
    let lines: [Line], active: Int, focus: Int, found: (Int, Int) -> Void
    /// (the line that's being sung, the last one that was)
    static func find(_ lines: [Line], _ now: Double) -> (Int, Int) {
        var at = -1
        for (i, l) in lines.enumerated() { guard let s = l.starts else { continue }; if s <= now + 0.1 { at = i } else { break } }
        return (at >= 0 && lines[at].ends.map { now > $0 + 1.2 } == true ? -1 : at, at)
    }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !deck.playing && app.scrub == nil)) { t in
            Color.clear.onChange(of: t.date) { look() }
        }
        .onChange(of: deck.jumps) { look() }.onChange(of: app.scrub) { look() }
    }
    private func look() { let (a, f) = Follower.find(lines, (app.scrub ?? deck.position) - verses.shift); if a != active || f != focus { found(a, f) } }
}

/// Which word a piece of text is.
private struct Which: TextAttribute { let word: Int }

/// Words, lit up to where the song is, the light with a soft edge. Each comes up a little as it's sung, and the long ones glow.
private struct Sweep: TextRenderer {
    /// Where the song is; everything's lit when it's past the line.
    var now: Double
    /// How much light there is at all (0...1): it goes out slowly once a line is sung.
    var light: Double
    let words: [Word], dim: Double
    var animatableData: Double { get { light } set { light = newValue } }

    func draw(layout: Text.Layout, in c: inout GraphicsContext) {
        for line in layout {
            for run in line {
                let w = words[safe: run[Which.self]?.word ?? 0], long = max(w?.length ?? 0, 0.05), part = w.map { ((now - $0.start) / long).clamped(0, 1) } ?? 1
                var c = c
                let up = part * part * (3 - 2 * part)
                c.translateBy(x: 0, y: -2.2 * up * light)
                var low = c
                low.opacity = dim
                low.draw(run)
                if part <= 0 || light <= 0.001 { continue }
                c.opacity = light * (1 - dim * 0.2)
                if part < 1 {
                    let r = run.typographicBounds.rect, soft = r.height * 0.5, x = r.minX + part * (r.width + soft) - soft
                    if long > 0.9 { c.addFilter(.shadow(color: .white.opacity(0.55 * sin(.pi * part) * min((long - 0.9) / 1.2, 1)), radius: 9)) }
                    c.clipToLayer { $0.fill(Path(r.insetBy(dx: -6, dy: -8)), with: .linearGradient(Gradient(colors: [.black, .clear]), startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x + soft, y: 0))) }
                }
                c.draw(run)
            }
        }
    }
}

private struct VerseRow: View, Equatable {
    let line: Line, note: String, on: Bool, away: Int, focused: Bool, synced: Bool, held: Bool, look: LyricsLook
    @Environment(\.look) private var p
    nonisolated static func == (a: VerseRow, b: VerseRow) -> Bool { a.on == b.on && a.away == b.away && a.focused == b.focused && a.held == b.held && a.synced == b.synced && a.note == b.note && a.look == b.look && a.line == b.line }

    var body: some View {
        let k = CGFloat(look.size / 100), (blur, seen) = sharpness
        VStack(alignment: .leading, spacing: 3) {
            if line.isBreak { Dots(line: line, on: on).frame(height: 44) } else {
                if line.backFirst { back(k) }
                if !line.words.isEmpty { sung(line.words, type(31 * k, 800), 0.37) } else if line.text.isEmpty { Color.clear.frame(height: 20 * k) } else { sung([Word(text: line.text)], type(31 * k, 800), 0.37) }
                if !line.backFirst { back(k) }
                if !note.isEmpty { Text(note).font(type(16 * k, 600)).foregroundStyle(p.text.opacity(on || !synced ? 0.72 : 0.4)).padding(.top, 2) }
            }
        }
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).padding(.vertical, 11 * CGFloat(look.gap / 100))
        .scaleEffect(on || !synced ? 1 : 0.96, anchor: .leading).blur(radius: blur * look.blur / 100).opacity(seen).animation(.smooth(duration: 0.42), value: on).animation(.smooth(duration: 0.42), value: away).animation(.smooth(duration: 0.35), value: held)
        .accessibilityElement().accessibilityLabel(line.text)
    }

    /// (how blurred it is, how much of it is seen): the further from what's sung, the less in focus.
    private var sharpness: (Double, Double) {
        let d = Double(away)
        if !synced || !held && focused && on { return (0, 1) }
        if held { return (0, on ? 1 : 0.9) }
        if !focused { return (min(d, 4) * 0.8, 1 - min(d, 5) * 0.08) }
        return d == 0 ? (0.6, 0.85) : (min(1.5 + (d - 1) * 0.75, 4), max(0.92 - d * 0.11, 0.42))
    }

    @ViewBuilder private func back(_ k: CGFloat) -> some View { if !line.back.isEmpty { sung(line.back, type(20 * k, 700), 0.27) } }

    @ViewBuilder private func sung(_ words: [Word], _ font: Font, _ dim: Double) -> some View {
        let text = words.enumerated().reduce(Text("")) { $0 + Text($1.element.row && $1.offset > 0 ? "\n" : "") + Text($1.element.text).customAttribute(Which(word: $1.offset)) }.font(font).foregroundStyle(p.glass || !synced ? Color.white : p.accent)
        if on, synced, line.wordTimed {
            TimelineView(.animation(paused: !deck.playing && app.scrub == nil)) { _ in let _ = deck.jumps; text.textRenderer(Sweep(now: (app.scrub ?? deck.position) - verses.shift, light: 1, words: words, dim: dim)) }
        } else { text.textRenderer(Sweep(now: .infinity, light: on || !synced ? 1 : 0, words: words, dim: dim)).animation(.easeOut(duration: on ? 0.2 : 0.55), value: on) }
    }
}

/// Three dots while nobody sings: a light goes over them, and the one that grows pushes the others aside.
private struct Dots: View {
    let line: Line, on: Bool
    var body: some View {
        TimelineView(.animation(paused: !on || !deck.playing && app.scrub == nil)) { _ in
            Canvas { c, s in
                let from = line.time ?? 0, long = line.end - from, gone = (app.scrub ?? deck.position) - verses.shift - from
                let out = on ? smooth((long - gone) / 0.6) : 1, all = on ? min(smooth(gone / 0.35), out) : 1
                Dots.draw(c, 2, s.height / 2, on ? (gone / max(long - 0.6, 0.1)).clamped(0, 1) * 3 : -9, on ? 0.6 + 0.4 * out : 1, all)
            }
        }
    }
    static func draw(_ c: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ front: Double, _ scale: Double, _ all: Double) {
        let size = 13.0, gap = 8.4
        let peaks = (0..<3).map { i -> Double in let d = front - Double(i) - 0.5; return exp(-d * d / 0.77) }, wide = peaks.map { size * (1 + 0.26 * $0) * scale }
        var at = Double(x) + ((size * 3 + gap * 2) * scale - wide.reduce(0, +) - gap * 2 * scale) / 2
        for i in 0..<3 { c.fill(Path(ellipseIn: CGRect(x: at, y: Double(y) - wide[i] / 2, width: wide[i], height: wide[i])), with: .color(.white.opacity((0.37 + 0.6 * max(peaks[i], 0.3 * smooth(front - Double(i)))) * all))); at += wide[i] + gap * scale }
    }
}
private func smooth(_ x: Double) -> Double { let v = x.clamped(0, 1); return v * v * (3 - 2 * v) }

/// While they're looked for, the light goes across the dots again and again.
private struct Waiting: View {
    var body: some View { TimelineView(.animation) { t in Canvas { c, s in Dots.draw(c, 0, s.height / 2, (t.date.timeIntervalSinceReferenceDate * 0.85).truncatingRemainder(dividingBy: 1) * 4.6 - 0.8, 1, 1) } }.frame(width: 120, height: 40).accessibilityLabel(t("Looking for lyrics…")) }
}
