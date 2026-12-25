// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

/// How long the lines take to their new places, and how far down the one that's sung stands.
private let JUMP = 0.78
private let ANCHOR = UnitPoint(x: 0, y: 0.2)

/// The song's lyrics, lit as they're sung; the lines around it are out of focus. A tap on one goes there.
struct VersesView: View {
    /// How much of its lower end is under the buttons.
    let low: CGFloat, edges: EdgeInsets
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
                            VerseRow(line: lines[i], note: notes[safe: i] ?? "", on: active == i, next: focus >= 0 && i == focus + 1, away: focus < 0 ? min(i, 5) : min(abs(i - focus), 9), focused: focus >= 0, synced: synced, held: held, look: look)
                                .equatable()
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall.all[i] = $0 }
                                // Each line sets off a little later than the one before it.
                                .keyframeAnimator(initialValue: CGFloat(0), trigger: without("keys") ? 0 : jump.number) { v, y in v.offset(y: y) } keyframes: { _ in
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
        .modifier(Ends(low: low, edges: edges))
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

/// The lines come out of nothing at both ends: more and more of the background lies over them there. (A mask over the lines would look the same,
/// but for that the phone has to put all of them together in a picture of its own first, again and again.)
private struct Ends: ViewModifier {
    let low: CGFloat
    /// How much of the screen there is above and under the player's own place.
    let edges: EdgeInsets
    func body(content: Content) -> some View {
        GeometryReader { g in
            let cut = max(low - 40, 0)
            if without("veil") { content.mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 36); Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 90); Color.clear.frame(height: cut) } } } else {
                content.frame(width: g.size.width, height: g.size.height).frame(height: max(g.size.height - cut, 0), alignment: .top).clipped()
                    .overlay(alignment: .top) { Veil(edges: edges, full: .top).frame(height: 36) }
                    .overlay(alignment: .bottom) { Veil(edges: edges, full: .bottom).frame(height: 90) }
            }
        }
    }
}
/// A piece of the player's background, right where it is behind it, that lets less and less through towards one side.
private struct Veil: View {
    let edges: EdgeInsets, full: UnitPoint
    var body: some View {
        GeometryReader { g in
            if let b = g.bounds(of: .named("player")) {
                Ground(player: true).frame(width: b.width + edges.leading + edges.trailing, height: b.height + edges.top + edges.bottom).offset(x: b.minX - edges.leading, y: b.minY - edges.top)
                    .frame(width: g.size.width, height: g.size.height, alignment: .topLeading).clipped()
            }
        }
        .mask { LinearGradient(colors: [.black, .clear], startPoint: full, endPoint: full == .top ? .bottom : .top) }
        .allowsHitTesting(false).accessibilityHidden(true)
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
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !deck.playing && app.scrub == nil || without("follow"))) { t in
            Color.clear.onChange(of: t.date) { look() }
        }
        .onChange(of: deck.jumps) { look() }.onChange(of: app.scrub) { look() }
    }
    private func look() { let (a, f) = Follower.find(lines, (app.scrub ?? deck.position) - verses.shift); if a != active || f != focus { found(a, f) } }
}

/// Which word a piece of text is.
private struct Which: TextAttribute { let word: Int }

/// Words as they're sung: the light flows along the row with a soft edge, and every word comes up as a whole while it's its turn. The ones that
/// are held glow.
private struct Sweep: @unchecked Sendable {
    /// Where the song is. nil: the words aren't timed, so they're all lit together.
    let now: Double?
    /// How much light there is at all (0...1): it comes and goes softly with the line, and the words settle back as it goes.
    let light: Double
    let words: [Word], dim: Double, rise: CGFloat

    private struct Piece { let word: Int; var runs: [Text.Layout.Run]; var box: CGRect; var up = 0.0, glow = 0.0 }
    private static let EDGE = Gradient(stops: (0...8).map { i -> Gradient.Stop in let v = Double(i) / 8; return Gradient.Stop(color: .black.opacity(1 - v * v * (3 - 2 * v)), location: CGFloat(v)) })

    func draw(_ layout: Text.Layout, _ c: GraphicsContext) {
        var rows: [[Piece]] = [], wide: [Int: CGFloat] = [:]
        for line in layout {
            var row: [Piece] = []
            for run in line {
                let w = run[Which.self]?.word ?? -1, box = run.typographicBounds.rect
                wide[w, default: 0] += box.width
                if let i = row.indices.last, row[i].word == w { row[i].runs.append(run); row[i].box = row[i].box.union(box) } else { row.append(Piece(word: w, runs: [run], box: box)) }
            }
            if !row.isEmpty { rows.append(row) }
        }
        // (A word that goes on in the next row is sung on there.)
        var gone: [Int: CGFloat] = [:]
        for var row in rows {
            let box = row.dropFirst().reduce(row[0].box) { $0.union($1.box) }
            var flow: Sung?
            if let now {
                var parts: [Sung.Piece] = []
                for i in row.indices {
                    let n = row[i].word
                    guard let w = words[safe: n] else { continue }
                    let all = max(wide[n] ?? 1, 1), had = gone[n] ?? 0, from = Double(had / all), part = Double(row[i].box.width / all), start = w.start + from * w.length, long = part * w.length
                    gone[n] = had + row[i].box.width
                    let back = row[i].runs[0].layoutDirection == .rightToLeft, left = Double(row[i].box.minX), right = Double(row[i].box.maxX)
                    parts.append(.init(start: start, end: start + long, from: back ? right : left, to: back ? left : right))
                    row[i].up = Sung.up(now, start, long) * light
                    row[i].glow = Sung.glow(now, start, long) * light
                }
                flow = Sung(parts.sorted { $0.start < $1.start }, soft: Double(box.height) * 1.15)
            } else { for i in row.indices { row[i].up = light } }

            var low = c
            low.opacity = dim
            put(row, low)
            if light <= 0.001 { continue }
            var lit = c
            lit.opacity = light * (1 - dim * 0.2)
            if let now, let flow {
                if flow.isAhead(now) { continue }
                if !flow.isOver(now) {
                    let x = CGFloat(flow.front(now)), half = CGFloat(flow.soft * flow.way / 2)
                    lit.clipToLayer { $0.fill(Path(box.insetBy(dx: -18, dy: -18)), with: .linearGradient(Sweep.EDGE, startPoint: CGPoint(x: x - half, y: 0), endPoint: CGPoint(x: x + half, y: 0))) }
                }
            }
            put(row, lit, glows: true)
        }
    }

    /// Every word at its height. (Left to itself, the text engine moves letters by whole pixels, each on its own: a word that comes up slowly
    /// would do it letter by letter.)
    private func put(_ row: [Piece], _ c: GraphicsContext, glows: Bool = false) {
        for p in row {
            var c = c
            c.translateBy(x: 0, y: -rise * CGFloat(p.up))
            if glows, p.glow > 0.01 { c.addFilter(.shadow(color: .white.opacity(0.6 * p.glow), radius: 10)) }
            for r in p.runs { c.draw(r, options: .disablesSubpixelQuantization) }
        }
    }
}

/// Out of focus. What's behind the lines moves all the time, and the phone would work the blur out again for every picture; so it's drawn into a
/// picture of its own once, together with its blur, and that's only laid over the rest.
private struct Soft: ViewModifier {
    let radius: Double
    func body(content: Content) -> some View {
        if radius < 0.01 { content } else if without("bake") { content.blur(radius: radius) } else { content.blur(radius: radius).padding(14).drawingGroup().padding(-14) }
    }
}

/// A line. While it's sung, right before that and a moment after, its words are drawn one by one; at all other times it's plain text, which costs
/// the phone nothing. The two take turns while the line is blurred and on its way, so it isn't seen.
private struct VerseRow: View, Equatable {
    let line: Line, note: String, on: Bool, next: Bool, away: Int, focused: Bool, synced: Bool, held: Bool, look: LyricsLook
    /// It was sung a moment ago, and the light on it is still going.
    @State private var glows = false
    @Environment(\.look) private var p
    nonisolated static func == (a: VerseRow, b: VerseRow) -> Bool { a.on == b.on && a.next == b.next && a.away == b.away && a.focused == b.focused && a.held == b.held && a.synced == b.synced && a.note == b.note && a.look == b.look && a.line == b.line }

    var body: some View {
        let k = CGFloat(look.size / 100), (blur, seen) = sharpness, soft = blur * look.blur / 100, live = synced && (on || next || glows) || line.isBreak || without("rest")
        ZStack(alignment: .topLeading) {
            words(k, live: false).modifier(Soft(radius: live ? 0 : soft)).opacity(live ? 0 : 1).animation(.linear(duration: 0.14), value: live)
            if live { words(k, live: true).blur(radius: soft).transition(.opacity.animation(.linear(duration: 0.14))) }
        }
        .padding(.vertical, 11 * CGFloat(look.gap / 100))
        .scaleEffect(on || !synced ? 1 : 0.96, anchor: .leading).opacity(seen).animation(.smooth(duration: 0.42), value: on).animation(.smooth(duration: 0.42), value: away).animation(.smooth(duration: 0.35), value: held)
        .task(id: on) { if on { glows = true } else if glows { try? await Task.sleep(for: .seconds(0.9)); if !Task.isCancelled { glows = false } } }
        .accessibilityElement().accessibilityLabel(line.text)
    }

    private func words(_ k: CGFloat, live: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if line.isBreak { if live { Dots(line: line, on: on).frame(height: 44) } else { Color.clear.frame(height: 44) } } else {
                if line.backFirst { back(k, live) }
                if !line.words.isEmpty { sung(line.words, 31 * k, 800, 0.37, live) } else if line.text.isEmpty { Color.clear.frame(height: 20 * k) } else { sung([Word(text: line.text)], 31 * k, 800, 0.37, live) }
                if !line.backFirst { back(k, live) }
                if !note.isEmpty { Text(note).font(type(16 * k, 600)).foregroundStyle(p.text.opacity(on || !synced ? 0.72 : 0.4)).padding(.top, 2) }
            }
        }
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }

    /// (how blurred it is, how much of it is seen): the further from what's sung, the less in focus.
    private var sharpness: (Double, Double) {
        let d = Double(away)
        if !synced || !held && focused && on { return (0, 1) }
        if held { return (0, on ? 1 : 0.9) }
        if !focused { return (min(d, 4) * 0.8, 1 - min(d, 5) * 0.08) }
        // (The ones that far away aren't on the screen.)
        return d == 0 ? (0.6, 0.85) : (away > 8 ? 0 : min(1.5 + (d - 1) * 0.75, 4), max(0.92 - d * 0.11, 0.42))
    }

    @ViewBuilder private func back(_ k: CGFloat, _ live: Bool) -> some View { if !line.back.isEmpty { sung(line.back, 20 * k, 700, 0.27, live) } }

    private func sung(_ words: [Word], _ size: CGFloat, _ weight: Int, _ dim: Double, _ live: Bool) -> some View {
        let text = words.enumerated().reduce(Text("")) { $0 + Text($1.element.row && $1.offset > 0 ? "\n" : "") + Text($1.element.text).customAttribute(Which(word: $1.offset)) }.font(type(size, weight)).foregroundStyle(p.glass || !synced ? Color.white : p.accent)
        let timed = synced && line.wordTimed
        return Group {
            if live {
                // The text itself only says where everything goes; it's drawn from that.
                text.opacity(0).overlayPreferenceValue(Text.LayoutKey.self) { all in
                    GeometryReader { g in
                        if let l = all.first { Sung.Drawn(layout: l.layout, at: g[l.origin], words: words, timed: timed, moves: timed && (on || glows), dim: dim, rise: size * 0.1, light: on ? 1 : 0).animation(.easeOut(duration: on ? 0.3 : 0.75), value: on) }
                    }
                }
            } else { text.opacity(synced ? dim : 0.95) }
        }
    }
}
private extension Sung {
    /// The words of a line with the light on them, drawn beside the main thread: that one has other things to do, and would have to wait for the
    /// screen with every picture.
    struct Drawn: View, Animatable {
        let layout: Text.Layout, at: CGPoint, words: [Word], timed: Bool, moves: Bool, dim: Double, rise: CGFloat
        var light: Double
        var animatableData: Double { get { light } set { light = newValue } }
        /// Room for what comes up and glows.
        private static var ROOM: CGFloat { 18 }

        var body: some View {
            TimelineView(.animation(paused: !moves || !deck.playing && app.scrub == nil || without("sweep"))) { frame in
                let _ = deck.jumps, sweep = Sweep(now: timed ? verses.clock(frame.date) : nil, light: light, words: words, dim: dim, rise: rise), layout = layout, at = at
                Canvas(rendersAsynchronously: true) { c, _ in
                    c.translateBy(x: at.x + Drawn.ROOM, y: at.y + Drawn.ROOM)
                    sweep.draw(layout, c)
                }
            }
            .padding(-Drawn.ROOM)
        }
    }
}

/// Three dots while nobody sings: a light goes over them, and the one that grows pushes the others aside.
private struct Dots: View {
    let line: Line, on: Bool
    var body: some View {
        TimelineView(.animation(paused: !on || !deck.playing && app.scrub == nil || without("dots"))) { frame in
            let from = line.time ?? 0, long = line.end - from, gone = verses.clock(frame.date) - from
            Canvas(rendersAsynchronously: true) { c, s in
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
    var body: some View { TimelineView(.animation) { t in Canvas(rendersAsynchronously: true) { c, s in Dots.draw(c, 0, s.height / 2, (t.date.timeIntervalSinceReferenceDate * 0.85).truncatingRemainder(dividingBy: 1) * 4.6 - 0.8, 1, 1) } }.frame(width: 120, height: 40).accessibilityLabel(t("Looking for lyrics…")) }
}
