// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI
import UIKit

/// A swipe to the side. One that goes up or down isn't its business, so what's under the finger can still be pulled down, or scrolled.
struct Sideways: UIGestureRecognizerRepresentable {
    var on = true
    let moved: (CGFloat) -> Void
    /// How far it went in the end, and how fast (points a second); nil: it was called off.
    let done: ((far: CGFloat, fast: CGFloat)?) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.maximumNumberOfTouches = 1
        g.delegate = context.coordinator
        return g
    }
    func updateUIGestureRecognizer(_ g: UIPanGestureRecognizer, context: Context) { g.isEnabled = on }
    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        let far = g.translation(in: g.view).x
        switch g.state {
        case .changed: moved(far)
        case .ended: done((far, g.velocity(in: g.view).x))
        case .cancelled, .failed: done(nil)
        default: break
        }
    }
    final class Judge: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let v = (g as? UIPanGestureRecognizer)?.velocity(in: g.view) else { return false }
            return abs(v.x) > abs(v.y) * 1.2
        }
    }
}

/// Pulled down, the player closes, wherever the finger is. The phone sees to that by itself, and the player hangs on the finger then; but not
/// where something of its own listens to the finger. There it's done from here: once it's clear where the finger is going, it closes.
@MainActor final class Pull: NSObject, UIGestureRecognizerDelegate {
    static let shared = Pull()
    private weak var window: UIWindow?
    private var done = false

    func open(in w: UIWindow) {
        if w === window { return }
        window = w
        let g = UIPanGestureRecognizer(target: self, action: #selector(moved))
        g.maximumNumberOfTouches = 1
        g.cancelsTouchesInView = false
        g.delegate = self
        w.addGestureRecognizer(g)
    }

    @objc private func moved(_ g: UIPanGestureRecognizer) {
        if g.state == .began { done = false }
        guard !done, g.state == .changed || g.state == .ended else { return }
        let far = g.translation(in: window), fast = g.velocity(in: window)
        // (From the buttons at the lower end there isn't far to go.)
        let room = (window?.bounds.height ?? 800) - g.location(in: window).y + far.y, enough = min(56, max(room * 0.45, 24))
        let meant = far.y > abs(far.x) * 1.2 && (far.y > enough || g.state == .ended && far.y > 18 && fast.y > 400)
        // The phone is at it already, and the player hangs on the finger. But when it's let go of, the phone often thinks that it wasn't far
        // enough and puts it back: then it's closed after all, unless the finger was on its way up again.
        if Yield.front?.transitionCoordinator != nil {
            guard g.state == .ended else { return }
            done = true
            if meant, fast.y > -120 { Task { await finish() } }
            return
        }
        guard meant else { return }
        done = true
        app.player = false
    }
    private func finish() async {
        for _ in 0..<80 {
            try? await Task.sleep(for: .milliseconds(20))
            if !app.player { return }
            if Yield.front?.transitionCoordinator == nil { app.player = false; return }
        }
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard app.player, app.sheet == nil, let w = window, let v = (g as? UIPanGestureRecognizer)?.velocity(in: w), v.y > abs(v.x) * 1.2 else { return false }
        // The lyrics and the queue are scrolled, unless they're at their very top.
        var under = w.hitTest(g.location(in: w), with: nil)
        while let x = under {
            if let s = x as? UIScrollView, s.isScrollEnabled, s.contentOffset.y > 2 - s.adjustedContentInset.top { return false }
            under = x.superview
        }
        return true
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
