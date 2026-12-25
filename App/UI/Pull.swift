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
    /// Where the finger went down. (How far it's gone is measured from there: what the phone says only counts from where it noticed that the
    /// finger was moving.)
    private var start = CGPoint.zero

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
        let at = g.location(in: window), far = CGPoint(x: at.x - start.x, y: at.y - start.y), fast = g.velocity(in: window)
        // (From the buttons at the lower end there isn't far to go.)
        let enough = min(56, max(((window?.bounds.height ?? 800) - start.y) * 0.45, 24))
        let meant = far.y > abs(far.x) * 1.2 && (far.y > enough || g.state == .ended && far.y > 18 && fast.y > 400)
        // The phone is at it already, and the player hangs on the finger: nothing to do until it's let go of. But then the phone often thinks
        // that it wasn't far enough, and puts it back. So it's closed from here too, unless the finger was on its way up again.
        let busy = Yield.front?.transitionCoordinator != nil
        if busy, g.state != .ended { return }
        guard meant, !busy || fast.y > -120 else { return }
        done = true
        close()
    }

    /// Closes the player, and makes sure of it: while the phone is closing it itself, or putting it back, it doesn't hear anybody else.
    private func close() {
        let root = window?.rootViewController, it = root?.presentedViewController
        app.player = false
        Task {
            for _ in 0..<400 {
                try? await Task.sleep(for: .milliseconds(30))
                guard !app.player, let root, let it, root.presentedViewController === it else { return }
                if !it.isBeingDismissed, it.transitionCoordinator == nil, root.transitionCoordinator == nil { it.dismiss(animated: true) }
            }
        }
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard app.player, app.sheet == nil, let w = window else { return false }
        let at = g.location(in: w)
        guard at.y - start.y > abs(at.x - start.x) * 1.2 else { return false }
        // The lyrics and the queue are scrolled, unless they're at their very top.
        var under = w.hitTest(start, with: nil)
        while let x = under {
            if let s = x as? UIScrollView, s.isScrollEnabled, s.contentOffset.y > 2 - s.adjustedContentInset.top { return false }
            under = x.superview
        }
        return true
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { if g.numberOfTouches == 0 { start = touch.location(in: window) }; return true }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
