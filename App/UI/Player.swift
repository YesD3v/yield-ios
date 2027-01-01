// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import AVKit
import MediaPlayer
import SwiftUI

/// The player: the cover, or the lyrics or the queue in its place, and under it everything there's to hold on to.
struct Player: View {
    @State private var chrome = true
    @State private var touched = 0
    /// The one on the whole screen lies over it: nothing in here has to move.
    @State private var covered = false
    @Environment(\.look) private var p

    var body: some View {
        let mode = app.playerShows, hides = mode == 1 && app.set.barHides && !verses.lines.isEmpty
        GeometryReader { g in
            if let s = stage.current {
                let w = g.size.width, h = g.size.height, tools: CGFloat = mode == 0 ? 344 : 236, room = h - 30 - tools
                let side = max(min(w - 52, room - 12), 120) * (app.set.coverSize / 100).clamped(0.5, 1)
                let at = mode == 0 ? CGRect(x: (w - side) / 2, y: 30 + (room - side) / 2, width: side, height: side) : CGRect(x: 22, y: 26, width: 54, height: 54)
                ZStack(alignment: .topLeading) {
                    if mode == 1, !covered { VersesView(low: chrome ? tools : 24) { show in touched += 1; if chrome != show { withAnimation(.smooth(duration: show ? 0.26 : 0.5)) { chrome = show } } }.padding(.top, 92).transition(.opacity.combined(with: .offset(y: 40))) }
                    if mode == 2 { QueueView(low: tools).padding(.top, 92).transition(.opacity.combined(with: .offset(y: 40))) }
                    if mode != 0 { small(s).padding(.leading, 88).padding(.trailing, 12).frame(height: 54).padding(.top, 26).transition(.opacity.combined(with: .offset(y: 24))) }
                    BigCover(song: s, at: at, mode: mode)
                    Capsule().fill(p.text.opacity(0.3)).frame(width: 38, height: 5).frame(maxWidth: .infinity).padding(.top, 6).onTapGesture { app.player = false }.accessibilityLabel(t("Close")).accessibilityAddTraits(.isButton)
                    Controls(song: s, mode: mode) { touched += 1 }.padding(.horizontal, 24).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 4)
                        .opacity(chrome ? 1 : 0).offset(y: chrome ? 0 : 46).allowsHitTesting(chrome).simultaneousGesture(TapGesture().onEnded { if mode == 1 { touched += 1 } })
                    if app.set.showStats, !stage.isFar { StatsNote().padding(.top, mode == 0 ? 30 : 90).padding(.leading, 14).allowsHitTesting(false) }
                }
            } else {
                // The device that's controlled plays nothing, or nobody chose anything yet.
                VStack(spacing: 16) {
                    Capsule().fill(p.text.opacity(0.3)).frame(width: 38, height: 5).padding(.top, 6).onTapGesture { app.player = false }.accessibilityLabel(t("Close")).accessibilityAddTraits(.isButton)
                    Spacer()
                    Image(systemName: sync.driven.map { Sync.icon($0.system) } ?? "music.note").font(.system(size: 64, weight: .semibold)).foregroundStyle(p.text.opacity(0.35))
                    if let d = sync.driven { Text(d.name).font(type(23, 700, wide: 1.08)).foregroundStyle(p.text) }
                    Text(t(stage.isFar ? "Nothing is playing there" : "Nothing is playing")).font(type(16)).foregroundStyle(p.subtle)
                    if stage.isFar { Pill(t("Devices"), "desktopcomputer") { sync.press() }.padding(.top, 8) }
                    Spacer(); Spacer()
                }
                .frame(maxWidth: .infinity)
            }
        }
        .background { Backdrop(player: true, still: covered) }.accessibilityElement(children: .contain).accessibilityIdentifier("player")
        .task(id: app.full) { if app.full { try? await Task.sleep(for: .seconds(0.8)); if !Task.isCancelled { covered = true } } else { covered = false } }.sensoryFeedback(.selection, trigger: mode)
        // While the lyrics are read, the buttons go after a while.
        .task(id: "\(hides) \(touched) \(stage.playing) \(app.scrub != nil)") {
            if !hides || !stage.playing || app.scrub != nil { if !chrome { withAnimation(.smooth(duration: 0.26)) { chrome = true } }; return }
            try? await Task.sleep(for: .seconds(app.set.barSeconds))
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.5)) { chrome = false } }
        }
        .fullScreenCover(isPresented: Binding(get: { app.full }, set: { app.full = $0 })) { FullPlayer().environment(\.look, theme.dark).environment(\.colorScheme, .dark).preferredColorScheme(.dark).modifier(Sheets(over: 2)) }
        .onChange(of: mode == 1 && !chrome) { app.bare = $1 }.onDisappear { app.bare = false }.persistentSystemOverlays(mode == 1 && !chrome ? .hidden : .automatic)
    }

    /// The song, small, next to its cover.
    private func small(_ s: Track) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) { Moving(s.title, type(17, 700), p.text); Marks(song: s, lossless: true) }
                Button { if let a = s.everyone.first { app.open(a) } } label: { Moving(s.artist, type(14.5), p.subtle) }.buttonStyle(.press)
            }
            Spacer(minLength: 6)
            Heart(song: s, size: 21, box: 42)
            More(size: 18, box: 42) { app.menu(s) }
        }
    }
}

/// The cover: at its big place, or at the head of the lyrics and the queue. Wiped, it's the next song or the one before.
private struct BigCover: View {
    let song: Track, at: CGRect, mode: Int
    @State private var x: CGFloat = 0
    var body: some View {
        // Paused, it steps back; when the music goes on it comes forward again.
        let back = mode == 0 && !stage.playing && !stage.busy
        SongCover(song: song, px: 1080, under: 160).frame(width: at.width, height: at.height).clipShape(.rect(cornerRadius: mode == 0 ? 26 : 12, style: .continuous)).contentShape(.rect)
            .scaleEffect(back ? 0.84 : 1).animation(.spring(duration: 0.55, bounce: 0.32), value: back)
            .onTapGesture { if mode != 0 { withAnimation(.spring(duration: 0.5, bounce: 0.18)) { app.playerShows = 0 } } }.menu(song)
            .gesture(Sideways(on: mode == 0) { x = $0 } done: { end in
                guard let end, abs(end.far) > at.width * 0.24 || abs(end.fast) > 700 && abs(end.far) > 20 else { return withAnimation(.spring(duration: 0.4, bounce: 0.2)) { x = 0 } }
                let way: CGFloat = end.far < 0 ? -1 : 1
                withAnimation(.easeOut(duration: 0.17)) { x = way * at.width * 1.25 } completion: {
                    if way < 0 { stage.skip() } else { stage.previous() }
                    x = -way * at.width * 0.5
                    withAnimation(.spring(duration: 0.45, bounce: 0.2)) { x = 0 }
                }
            })
            .offset(x: at.minX + x, y: at.minY).accessibilityLabel("\(song.title), \(song.artist)").accessibilityIdentifier("song")
    }
}

private struct Controls: View {
    let song: Track, mode: Int
    let touch: () -> Void
    @Namespace private var space
    @Environment(\.look) private var p

    private func go(_ m: Int) { withAnimation(.spring(duration: 0.5, bounce: 0.18)) { app.playerShows = mode == m ? 0 : m } }

    var body: some View {
        VStack(spacing: 0) {
            if mode == 0 {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) { Moving(song.title, type(23, 700, wide: 1.08), p.text); Marks(song: song, lossless: true) }
                        Button { if let a = song.everyone.first { app.open(a) } } label: { Moving(song.artist, type(17), p.subtle) }.buttonStyle(.press)
                    }
                    Spacer(minLength: 10)
                    GlassEffectContainer(spacing: 8) { HStack(spacing: 8) { Heart(song: song, size: 19, box: 42).plate(.circle, p, touch: true); More(size: 17, box: 42) { app.menu(song) }.plate(.circle, p, touch: true) } }
                }
                .frame(height: 62).transition(.opacity)
            } else if mode == 1 {
                // What can be done with the words stands where the title was.
                HStack(spacing: 10) {
                    Spacer()
                    Round("translate", t("Translate lyrics"), size: 42, on: app.set.translateLyrics, busy: verses.translating) { touch(); app.change { $0.translateLyrics.toggle() }; verses.translate(asked: true) }
                    Round("textformat.size", t("Lyrics"), size: 42) { touch(); app.sheet = .words }
                    Round("arrow.up.left.and.arrow.down.right", t("Full screen"), size: 42) { app.full = true }
                }
                .padding(.bottom, 6).transition(.opacity)
            }
            Seek().padding(.top, mode == 0 ? 8 : 2)
            GlassEffectContainer(spacing: 16) {
                HStack(spacing: 0) {
                    Small(icon: stage.smart ? "sparkles" : "shuffle", label: t(stage.smart ? "Smart shuffle" : "Shuffle"), on: stage.shuffle) { stage.toggleShuffle() }
                    Spacer(minLength: 0)
                    Step(back: true, label: t("Previous")) { stage.previous() }
                    Spacer(minLength: 0)
                    PlayButton()
                    Spacer(minLength: 0)
                    Step(back: false, label: t("Next")) { stage.skip() }
                    Spacer(minLength: 0)
                    Small(icon: stage.repeats == .one ? "repeat.1" : "repeat", label: t("Repeat"), on: stage.repeats != .off) { stage.cycleRepeat() }
                }
            }
            .frame(height: 84).padding(.top, 2)
            if mode == 0 { Volume().padding(.top, 12).transition(.opacity) }
            let shown = buttons
            if !shown.isEmpty { HStack(spacing: 0) { ForEach(shown, id: \.self) { button($0, shown.count) } }.padding(5).plate(.capsule, p).padding(.top, 14) }
        }
    }

    /// The ones that were chosen in Settings. What only changes the sound of this phone isn't there while another device is controlled.
    private var buttons: [String] {
        app.set.playerButtons.filter { k in switch k { case "devices": sync.devices.contains { $0.remote.on }; case "sound", "speakers", "sleep": !stage.isFar; default: true } }
    }
    @ViewBuilder private func button(_ k: String, _ many: Int) -> some View {
        switch k {
        case "lyrics": tool("quote.bubble", t("Lyrics"), mode == 1) { go(1) }
        case "sound": tool("slider.horizontal.3", t("Speed and effects"), deck.soundNow.changed || deck.soundNow.eqEnabled) { app.sheet = .sound }
        case "speakers": Outputs().frame(width: 40, height: 40).frame(maxWidth: .infinity)
        case "devices":
            Button { sync.press() } label: {
                HStack(spacing: 7) {
                    Image(systemName: sync.driven.map { Sync.icon($0.system) } ?? "desktopcomputer").symbolVariant(stage.isFar ? .fill : .none).font(.system(size: 18, weight: .semibold))
                    if let d = sync.driven, many < 6 { Text(d.name).font(type(13.5, 700)).lineLimit(1).frame(maxWidth: 130) }
                }
                .foregroundStyle(stage.isFar ? p.accent : p.text.opacity(0.8)).padding(.horizontal, stage.isFar && many < 6 ? 16 : 0).frame(maxWidth: stage.isFar && many < 6 ? nil : .infinity).frame(height: 40)
                .background { if stage.isFar { Capsule().fill(p.glass ? Color.white.opacity(0.18) : p.selected) } }.contentShape(.rect)
            }
            .fixedSize(horizontal: stage.isFar && many < 6, vertical: false).buttonStyle(.press(0.9)).accessibilityLabel(t("Devices")).accessibilityAddTraits(stage.isFar ? .isSelected : []).accessibilityIdentifier("player devices")
        case "sleep": Menu { SleepItems() } label: { sign("moon", deck.sleepAt != nil || deck.sleepAfter) }.accessibilityLabel(t("Sleep timer"))
        case "queue": tool("list.bullet", t("Queue"), mode == 2) { go(2) }
        case "full": tool("arrow.up.left.and.arrow.down.right", t("Full screen"), false) { app.full = true }
        case "playlist": Menu { Entries(app.choices([song])) } label: { sign("text.badge.plus", false) }.accessibilityLabel(t("Add to playlist"))
        case "radio": tool("dot.radiowaves.left.and.right", t("Start radio"), false) { deck.radio(song) }
        case "download": Menu { Entries(loads.items([song], nil)) } label: { sign(Offline.has(song.key) ? "checkmark.circle" : "arrow.down.circle", Offline.has(song.key)) }.accessibilityLabel(t("Download"))
        case "share": tool("square.and.arrow.up", t("Share"), false) { app.share(song) }
        default: EmptyView()
        }
    }

    private func sign(_ icon: String, _ on: Bool) -> some View {
        Image(systemName: icon).symbolVariant(on ? .fill : .none).font(.system(size: 18, weight: .semibold)).foregroundStyle(on ? p.accent : p.text.opacity(0.8)).contentTransition(.symbolEffect(.replace)).frame(maxWidth: .infinity).frame(height: 40).contentShape(.rect)
    }
    private func tool(_ icon: String, _ label: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { sign(icon, on).background { if on { Capsule().fill(p.glass ? Color.white.opacity(0.18) : p.selected).matchedGeometryEffect(id: "lit \(icon == "slider.horizontal.3" ? icon : "")", in: space) } } }.buttonStyle(.press(0.88)).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }
}
/// Play and pause: a white sign on glass, like the ones next to it. In Halftone it's the one that's filled.
struct PlayButton: View {
    var size: CGFloat = 78
    @Environment(\.look) private var p
    var body: some View {
        let on = stage.playing || stage.busy
        Button { stage.toggle() } label: { PlayState(size: size * 0.54, color: app.set.plainPlay ? p.text : p.onAccent).modifier(Drop(size: size, more: size * 0.22, trigger: on, tint: app.set.plainPlay ? nil : p.accent)) }
            .buttonStyle(.press(app.set.plainPlay && p.glass ? 1 : 0.92)).sensoryFeedback(.impact(weight: .medium), trigger: on).accessibilityLabel(t(on ? "Pause" : "Play"))
    }
}
struct Step: View {
    let back: Bool, label: String
    var size: CGFloat = 58
    let act: () -> Void
    @State private var n = 0
    @Environment(\.look) private var p
    var body: some View {
        Button { n += 1; act() } label: { SkipSign(back: back, n: n, size: size * 0.465, color: p.text).modifier(Drop(size: size, more: size * 0.22, trigger: n)) }
            .buttonStyle(.press(p.glass ? 1 : 0.86)).sensoryFeedback(.impact(weight: .light), trigger: n).accessibilityLabel(label)
    }
}
struct Small: View {
    let icon: String, label: String, on: Bool, act: () -> Void
    @Environment(\.look) private var p
    var body: some View {
        Button(action: act) { Image(systemName: icon).font(.system(size: 17, weight: .bold)).foregroundStyle(on ? p.accent : p.text.opacity(0.6)).contentTransition(.symbolEffect(.replace)).frame(width: 44, height: 40).background { if on { Capsule().fill(p.glass ? Color.white.opacity(0.18) : p.selected).transition(.scale(scale: 0.6).combined(with: .opacity)) } }.contentShape(.rect).animation(.smooth(duration: 0.25), value: on) }
            .buttonStyle(.press(0.84)).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// When the music stops by itself.
private struct SleepItems: View {
    var body: some View {
        let left = deck.sleepAt.map { $0.timeIntervalSinceNow / 60 }
        ForEach([5, 15, 30, 45, 60, 90], id: \.self) { n in Button { deck.sleepAfter = false; deck.sleep(n); app.done(tf("Pauses in {0} minutes", n)) } label: { if let left, abs(left - Double(n)) < 0.6 { Label(tf("{0} minutes", n), systemImage: "checkmark") } else { Text(tf("{0} minutes", n)) } } }
        Button { deck.sleep(nil); deck.sleepAfter = true; app.done(t("Pauses when this song ends")) } label: { if deck.sleepAfter { Label(t("When this song ends"), systemImage: "checkmark") } else { Text(t("When this song ends")) } }
        if left != nil || deck.sleepAfter { Divider(); Button { deck.sleepAfter = false; deck.sleep(nil) } label: { Text(t("Turn it off")); if let left { Text(tf("{0} min left", max(Int(left) + 1, 1))) }; Image(systemName: "xmark") } }
    }
}

/// How far along the song is. It gets thicker under the finger, and only goes there when it's let go of.
struct Seek: View {
    @State private var held = false
    @State private var start: Double? = nil
    @State private var gone: Task<Void, Never>? = nil
    @Environment(\.look) private var p

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: !stage.playing || app.scrub != nil)) { _ in
            let _ = (stage.jumps, stage.version), long = stage.length, now = app.scrub ?? stage.position, part = long > 0 ? (now / long).clamped(0, 1) : 0
            VStack(spacing: 5) {
                GeometryReader { g in
                    let w = g.size.width, high: CGFloat = held ? 13 : 7
                    ZStack(alignment: .leading) {
                        Capsule().fill(p.rail)
                        Capsule().fill(p.rail).frame(width: w * (long > 0 ? (stage.buffered / long).clamped(0, 1) : 0))
                        Capsule().fill(p.accent.opacity(held ? 1 : 0.92)).frame(width: max(w * part, high))
                    }
                    .frame(height: high).padding(.horizontal, held ? -5 : 0).frame(maxHeight: .infinity).contentShape(Rectangle().inset(by: -10))
                    .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                        gone?.cancel()
                        if start == nil { start = part; withAnimation(.spring(duration: 0.3, bounce: 0.3)) { held = true } }
                        if abs(d.translation.width) > 3 { app.scrub = ((start! + d.translation.width / w).clamped(0, 1)) * long }
                    }.onEnded { d in
                        let to = abs(d.translation.width) > 3 ? app.scrub ?? now : (d.location.x / w).clamped(0, 1) * long
                        start = nil
                        withAnimation(.spring(duration: 0.35, bounce: 0.2)) { held = false }
                        // (It was the player that was pulled down, not the song that was moved.)
                        if abs(d.translation.height) > 26, abs(d.translation.height) > abs(d.translation.width) { app.scrub = nil; return }
                        app.scrub = to
                        stage.seek(to)
                        // It stays there until the player has got there too.
                        gone = Task { try? await Task.sleep(for: .milliseconds(420)); if !Task.isCancelled { app.scrub = nil } }
                    })
                }
                .frame(height: 24)
                HStack { Text(clock(now)); Spacer(); Text("-\(clock(max(long - now, 0)))") }.font(type(12.5, 600)).monospacedDigit().foregroundStyle(held ? p.text : p.subtle).offset(y: held ? 3 : 0)
            }
        }
        .sensoryFeedback(.selection, trigger: held)
        .accessibilityElement().accessibilityLabel(t("Position")).accessibilityValue(clock(stage.position)).accessibilityAdjustableAction { stage.seek(stage.position + ($0 == .increment ? 10 : -10)) }
    }
}

/// How loud the phone is.
struct Volume: View {
    @Environment(\.look) private var p
    var body: some View {
        if stage.isFar {
            let now = stage.volume
            HStack(spacing: 12) {
                Image(systemName: "speaker.fill").font(.system(size: 12)).foregroundStyle(p.subtle)
                Rail(part: now, color: p.text.opacity(0.78)) { stage.loud($0) }
                Image(systemName: "speaker.wave.3.fill").font(.system(size: 12)).foregroundStyle(p.subtle)
            }
            .accessibilityElement().accessibilityLabel(t("Volume")).accessibilityValue("\(Int(now * 100)) %").accessibilityAdjustableAction { stage.loud((now + ($0 == .increment ? 0.0625 : -0.0625)).clamped(0, 1)) }
        } else { OwnVolume() }
    }
}
/// A line that's pulled: it gets thicker under the finger. (Another device is told while the finger moves, but not with every dot of it.)
private struct Rail: View {
    let part: Double, color: Color, set: (Double) -> Void
    @State private var at: Double?
    @State private var start: Double?
    @State private var told = Date.distantPast
    @Environment(\.look) private var p
    init(part: Double, color: Color, set: @escaping (Double) -> Void) { self.part = part; self.color = color; self.set = set }
    var body: some View {
        GeometryReader { g in
            let w = max(g.size.width, 1), high: CGFloat = start != nil ? 11 : 6
            ZStack(alignment: .leading) { Capsule().fill(p.rail); Capsule().fill(color).frame(width: max(w * (at ?? part).clamped(0, 1), 0)) }.clipShape(.capsule).frame(height: high).frame(maxHeight: .infinity).contentShape(Rectangle().inset(by: -8))
                .gesture(DragGesture(minimumDistance: 2).onChanged { d in
                    if start == nil, abs(d.translation.height) > abs(d.translation.width) { return }
                    if start == nil { withAnimation(.spring(duration: 0.3)) { start = part } }
                    let to = (start! + d.translation.width / w).clamped(0, 1)
                    at = to
                    if Date().timeIntervalSince(told) > 0.12 { told = Date(); set(to) }
                }.onEnded { _ in if let at { set(at) }; at = nil; withAnimation(.spring(duration: 0.3)) { start = nil } })
        }
        .frame(height: 28)
    }
}
private struct OwnVolume: View {
    @State private var level = AVAudioSession.sharedInstance().outputVolume
    @State private var held = false
    @State private var start: Float? = nil
    @Environment(\.look) private var p
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill").font(.system(size: 12)).foregroundStyle(p.subtle)
            GeometryReader { g in
                ZStack(alignment: .leading) { Capsule().fill(p.rail); Capsule().fill(p.text.opacity(held ? 0.95 : 0.75)).frame(width: g.size.width * CGFloat(level)) }.clipShape(.capsule).frame(height: held ? 11 : 6).frame(maxHeight: .infinity).contentShape(Rectangle().inset(by: -8))
                    .gesture(DragGesture(minimumDistance: 2).onChanged { d in
                        if start == nil, abs(d.translation.height) > abs(d.translation.width) { return }
                        if start == nil { start = level; withAnimation(.spring(duration: 0.3)) { held = true } }
                        level = (start! + Float(d.translation.width / g.size.width)).clamped(0, 1)
                        Loud.set(level)
                    }.onEnded { _ in start = nil; withAnimation(.spring(duration: 0.3)) { held = false } })
            }
            .frame(height: 28)
            Image(systemName: "speaker.wave.3.fill").font(.system(size: 12)).foregroundStyle(p.subtle)
        }
        // (While the phone's own slider is somewhere, it doesn't show its big one.)
        .background { Loud.Own().frame(width: 1, height: 1).opacity(0.02).allowsHitTesting(false) }
        .onReceive(AVAudioSession.sharedInstance().publisher(for: \.outputVolume).receive(on: DispatchQueue.main)) { if !held { level = $0 } }
        .accessibilityElement().accessibilityLabel(t("Volume")).accessibilityValue("\(Int(level * 100)) %").accessibilityAdjustableAction { level = (level + ($0 == .increment ? 0.0625 : -0.0625)).clamped(0, 1); Loud.set(level) }
    }
}
@MainActor enum Loud {
    private static let view = MPVolumeView()
    static func set(_ to: Float) { view.subviews.lazy.compactMap { $0 as? UISlider }.first?.value = to }
    struct Own: UIViewRepresentable { func makeUIView(context: Context) -> MPVolumeView { view }; func updateUIView(_ v: MPVolumeView, context: Context) {} }
}

/// The phone's own list of speakers and headphones.
struct Outputs: UIViewRepresentable {
    var color = UIColor.white
    func makeUIView(context: Context) -> AVRoutePickerView { let v = AVRoutePickerView(); v.prioritizesVideoDevices = false; v.tintColor = color.withAlphaComponent(0.8); v.activeTintColor = color; v.backgroundColor = .clear; return v }
    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}

/// What the playing song is made of, for those who like to know.
private struct StatsNote: View {
    var body: some View { TimelineView(.periodic(from: .now, by: 1)) { _ in Text(Engine.shared.about).font(type(11)).lineSpacing(2).foregroundStyle(.white.opacity(0.86)).padding(.horizontal, 11).padding(.vertical, 8).background(.black.opacity(0.55), in: .rect(cornerRadius: 12)) } }
}
