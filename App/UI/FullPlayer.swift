// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

/// Which ways the phone may be held. Everything is made for one way up; only the player on the whole screen turns along.
@MainActor enum Turn {
    private(set) static var all: UIInterfaceOrientationMask = .portrait
    private static var number = 0
    static func to(_ m: UIInterfaceOrientationMask) {
        all = m
        number += 1
        let n = number
        ask(m)
        // (While something comes up or goes away the phone doesn't listen: then it's asked again until it has turned.)
        Task {
            for wait in [0.35, 0.5, 0.8] {
                try? await Task.sleep(for: .seconds(wait))
                if n != number { return }
                let wide = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.effectiveGeometry.interfaceOrientation.isLandscape ?? false
                if m == .portrait && wide || m == .landscapeRight && !wide { ask(m) }
            }
        }
    }
    private static func ask(_ m: UIInterfaceOrientationMask) {
        for s in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for w in s.windows { var c = w.rootViewController; while let n = c { n.setNeedsUpdateOfSupportedInterfaceOrientations(); c = n.presentedViewController } }
            s.requestGeometryUpdate(.iOS(interfaceOrientations: m)) { e in DispatchQueue.main.async { Store.log("turn: \(e.localizedDescription)") } }
        }
    }
}

/// What plays, and nothing else on the whole screen: the cover, the words, and the keys while somebody wants them. It stays until it's closed, the
/// phone stays awake with it, and held sideways it lies down, too. With another device picked it's that one's player.
struct FullPlayer: View {
    @State private var chrome = true
    @State private var touched = 0
    @Environment(\.look) private var p

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, wide = w > h, words = !verses.lines.isEmpty || verses.busy
            ZStack(alignment: .topTrailing) {
                // (A tap next to the words brings the keys, or takes them away.)
                Color.clear.contentShape(.rect).onTapGesture { touch(!chrome) }
                if let s = stage.current {
                    if wide {
                        HStack(spacing: 34) {
                            let side = min(h - (chrome ? 196 : 92), w * (words ? 0.34 : 0.42))
                            VStack(spacing: 0) {
                                cover(s, side)
                                title(s, 21).padding(.top, 14)
                                if chrome { keys.padding(.top, 4).transition(.opacity.combined(with: .offset(y: 30))) }
                            }
                            .frame(width: w * (words ? 0.4 : 0.56)).frame(maxHeight: .infinity)
                            if words { lyrics(24) }
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        let side = min(w - 56, h * (words ? 0.38 : 0.5))
                        VStack(spacing: 0) {
                            if !words { Spacer() }
                            cover(s, side).padding(.top, words ? 52 : 0)
                            title(s, 24).padding(.horizontal, 28).padding(.top, 20)
                            if words { lyrics(chrome ? 196 : 24) } else { Spacer(); Spacer() }
                        }
                        .frame(maxWidth: .infinity)
                        if chrome { VStack(spacing: 6) { keys; Volume() }.padding(.horizontal, 28).padding(.bottom, 10).frame(maxHeight: .infinity, alignment: .bottom).transition(.opacity.combined(with: .offset(y: 50))) }
                    }
                } else {
                    VStack(spacing: 12) { Image(systemName: sync.driven.map { Sync.icon($0.system) } ?? "music.note").font(.system(size: 56, weight: .semibold)).foregroundStyle(p.text.opacity(0.35)); Text(t(stage.isFar ? "Nothing is playing there" : "Nothing is playing")).font(type(16)).foregroundStyle(p.subtle) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false)
                }
                if chrome { tools(wide).padding(.trailing, wide ? 4 : 16).padding(.top, wide ? 12 : 2).transition(.opacity.combined(with: .offset(y: -20))) }
            }
        }
        .background { Backdrop(player: true) }.accessibilityElement(children: .contain).accessibilityIdentifier("full player")
        .persistentSystemOverlays(.hidden).statusBarHidden()
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .task(id: "\(touched) \(stage.playing) \(app.scrub != nil) \(app.sheet == nil)") {
            if !stage.playing || app.scrub != nil || app.sheet != nil { if !chrome { withAnimation(.smooth(duration: 0.3)) { chrome = true } }; return }
            try? await Task.sleep(for: .seconds(max(app.set.barSeconds, 2.5)))
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.6)) { chrome = false } }
        }
    }
    private func touch(_ show: Bool) { touched += 1; if chrome != show { withAnimation(.smooth(duration: show ? 0.3 : 0.5)) { chrome = show } } }

    private func cover(_ s: Track, _ side: CGFloat) -> some View {
        let back = !stage.playing && !stage.busy
        return SongCover(song: s, px: 1080, under: 160).frame(width: max(side, 90), height: max(side, 90)).clipShape(.rect(cornerRadius: 22, style: .continuous)).shadow(color: .black.opacity(0.35), radius: 24, y: 10)
            .scaleEffect(back ? 0.9 : 1).animation(.spring(duration: 0.55, bounce: 0.3), value: back).contentShape(.rect).onTapGesture { touch(!chrome) }.accessibilityLabel("\(s.title), \(s.artist)")
    }
    private func title(_ s: Track, _ size: CGFloat) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 7) { Moving(s.title, type(size, 700, wide: 1.08), p.text, on: stage.playing); Marks(song: s) }
                Moving(s.artist, type(size * 0.72), p.subtle, on: stage.playing)
            }
            Spacer(minLength: 0)
            Heart(song: s, size: 20, box: 42)
        }
    }
    private func lyrics(_ low: CGFloat) -> some View { VersesView(low: low) { touch($0) }.frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity) }

    private var keys: some View {
        VStack(spacing: 2) {
            Seek()
            GlassEffectContainer(spacing: 14) {
                HStack(spacing: 0) {
                    Small(icon: stage.smart ? "sparkles" : "shuffle", label: t(stage.smart ? "Smart shuffle" : "Shuffle"), on: stage.shuffle) { touch(true); stage.toggleShuffle() }
                    Spacer(minLength: 0)
                    Step(back: true, label: t("Previous"), size: 50) { touch(true); stage.previous() }
                    Spacer(minLength: 0)
                    PlayButton(size: 64)
                    Spacer(minLength: 0)
                    Step(back: false, label: t("Next"), size: 50) { touch(true); stage.skip() }
                    Spacer(minLength: 0)
                    Small(icon: stage.repeats == .one ? "repeat.1" : "repeat", label: t("Repeat"), on: stage.repeats != .off) { touch(true); stage.cycleRepeat() }
                }
            }
            .frame(height: 70)
        }
    }

    /// What can be done with the screen itself.
    private func tools(_ wide: Bool) -> some View {
        HStack(spacing: 9) {
            if sync.devices.contains(where: { $0.remote.on }) { Round(sync.driven.map { Sync.icon($0.system) } ?? "desktopcomputer", t("Devices"), size: 40, on: stage.isFar) { touch(true); sync.press() } }
            Round("translate", t("Translate lyrics"), size: 40, on: app.set.translateLyrics, busy: verses.translating) { touch(true); app.change { $0.translateLyrics.toggle() }; verses.translate(asked: true) }
            Round("textformat.size", t("Lyrics"), size: 40) { touch(true); app.sheet = .words }
            Round(wide ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate", t("Turn"), size: 40) { touch(true); Turn.to(wide ? .portrait : .landscapeRight) }.accessibilityIdentifier("turn full")
            Round("arrow.down.right.and.arrow.up.left", t("Close"), size: 40) { app.full = false }.accessibilityIdentifier("close full")
        }
    }
}
