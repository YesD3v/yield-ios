// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

// The signs on the buttons that play: they turn into each other instead of being swapped.

/// Play, whose two halves become the two bars of pause.
private struct PlayShape: Shape {
    /// 0 is play, 1 is pause.
    var t: CGFloat
    var animatableData: CGFloat { get { t } set { t = newValue } }
    func path(in r: CGRect) -> Path {
        let k = min(r.width, r.height) / 24, x0 = r.midX - 12 * k, y0 = r.midY - 12 * k, t = t
        func at(_ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat) -> CGPoint { CGPoint(x: x0 + (ax + (bx - ax) * t) * k, y: y0 + (ay + (by - ay) * t) * k) }
        var p = Path()
        p.addLines([at(7, 4.9, 6.8, 5.4), at(13.2, 8.45, 9.2, 5.4), at(13.2, 15.55, 9.2, 18.6), at(7, 19.1, 6.8, 18.6)])
        p.closeSubpath()
        p.addLines([at(13.2, 8.45, 14.8, 5.4), at(19.6, 12, 17.2, 5.4), at(19.6, 12, 17.2, 18.6), at(13.2, 15.55, 14.8, 18.6)])
        p.closeSubpath()
        return p
    }
}

/// Two arrows. As `t` goes up by one they move on by one: the first goes, and a new one comes in behind.
private struct SkipShape: Shape {
    var t: CGFloat
    var animatableData: CGFloat { get { t } set { t = newValue } }
    func path(in r: CGRect) -> Path {
        let k = min(r.width, r.height) / 24, step = t - t.rounded(.down)
        var p = Path()
        for i in 0..<3 {
            // Which place it's at: 0 and 1 are where the two are seen, before and after them it's small.
            let place = CGFloat(i) + step - 1, size = min(1 + place, 2 - place).clamped(0, 1)
            if size < 0.02 { continue }
            let x = r.midX + (place - 0.5) * 9.8 * k, w = 3.6 * k * size, h = 5.9 * k * size
            p.addLines([CGPoint(x: x - w, y: r.midY - h), CGPoint(x: x + w, y: r.midY), CGPoint(x: x - w, y: r.midY + h)])
            p.closeSubpath()
        }
        return p
    }
}

/// A shape filled with a color, its corners rounded.
private struct Solid<S: Shape>: View {
    let shape: S, color: Color, size: CGFloat
    var body: some View { ZStack { shape.fill(color); shape.stroke(color, style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round, lineJoin: .round)) }.frame(width: size, height: size) }
}

struct PlaySign: View {
    /// It says pause: something plays.
    let on: Bool
    var size: CGFloat = 24
    let color: Color
    var body: some View { Solid(shape: PlayShape(t: on ? 1 : 0), color: color, size: size).animation(.spring(duration: 0.48, bounce: 0.36), value: on) }
}

/// What the playing song's button shows. A song that takes a while to come is waited for with a wheel.
struct PlayState: View {
    let size: CGFloat, color: Color
    @State private var slow = false
    var body: some View {
        let on = stage.playing || stage.busy
        ZStack {
            PlaySign(on: on, size: size, color: color).scaleEffect(slow ? 0.5 : 1).opacity(slow ? 0 : 1).blur(radius: slow ? 5 : 0)
            if slow { ProgressView().controlSize(size > 30 ? .large : .mini).tint(color).transition(.scale(scale: 0.5).combined(with: .opacity)) }
        }
        .animation(.spring(duration: 0.4, bounce: 0.2), value: slow)
        .task(id: stage.busy) { if stage.busy { try? await Task.sleep(for: .seconds(0.45)); if !Task.isCancelled { slow = true } } else { slow = false } }
    }
}

struct SkipSign: View {
    /// To the song before this one.
    var back = false
    /// Goes up with every tap.
    let n: Int
    var size: CGFloat = 24
    let color: Color
    var body: some View { Solid(shape: SkipShape(t: CGFloat(n)), color: color, size: size).animation(.spring(duration: 0.45, bounce: 0.24), value: n).scaleEffect(x: back ? -1 : 1) }
}

/// A round button of glass that swells for a moment whenever `trigger` changes, like a drop: close to others it runs together with them, and lets
/// go again.
struct Drop<T: Equatable>: ViewModifier {
    let size: CGFloat, more: CGFloat, trigger: T
    var tint: Color?
    @State private var full = false
    @Environment(\.look) private var p
    func body(content: Content) -> some View {
        let e = full ? more : 0
        content.frame(width: size + e, height: size + e).contentShape(.circle).plate(.circle, p, tint: tint, touch: true).padding(-e / 2)
            .onChange(of: trigger) { withAnimation(.spring(duration: 0.2, bounce: 0)) { full = true } completion: { withAnimation(.spring(duration: 0.55, bounce: 0.42)) { full = false } } }
    }
}
