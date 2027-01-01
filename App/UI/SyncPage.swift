// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

private func called(_ system: String) -> String { switch system { case "windows": t("Windows PC"); case "linux": t("Linux PC"); case "android": t("Android phone"); case "ios": t("iPhone"); default: "" } }

/// Settings, Device Sync: devices that keep each other alike, and what they do for each other.
struct SyncPage: View {
    @Environment(\.look) private var p

    var body: some View {
        Group {
            if let (from, all) = sync.held {
                Board("Should this go here, too?") {
                    SetRow("minus.circle", tf("{0} removed a lot at once", from), tf("{0} songs and {1} playlists. Nothing was removed here yet", all.count { $0.k.hasPrefix("like/") || $0.k.hasPrefix("in/") }, all.count { $0.k.hasPrefix("list/") }))
                    answers("Remove here too", "Keep them") { sync.settle(remove: $0) }
                }
            }
            switch sync.step {
            case .asked(let w, let n):
                Board("A device wants to sync") {
                    SetRow(Sync.icon(w.system), tf("{0} wants to sync with this device", w.name), t("Only say yes if that's your device, and if it shows the same number. You can always unsync:"))
                    number(n)
                    answers("Sync", "Decline") { sync.answer($0) }
                }
            case .failed(let why): Board("That didn't work") { SetRow("exclamationmark.circle", why, t("Nothing was changed. You can try again")) { Pill("OK", high: 36, size: 13.5) { sync.look() } } }
            default: EmptyView()
            }
            ForEach(sync.devices) { d in
                Board {
                    SureRow(Sync.icon(d.system), d.name, t(sync.up.contains(d.called) ? "Connected" : "Not in this network right now. It catches up when it's back"), button: "Unsync", asks: "Unsync?") { withAnimation(.smooth) { sync.letGo(d.called) } }
                    SwitchRow("books.vertical", "Library Sync", "Liked songs, playlists, saved albums, artists you follow, your history and recommendations", d.library.on) { sync.turn(d.called, \.library, $0) }
                    SwitchRow("play.circle", "Remote Control", "See what plays on your other device, control it, and add songs to its queue", d.remote.on) { sync.turn(d.called, \.remote, $0) }
                    SwitchRow("paintpalette", "Appearance Sync", "Theme, colors, fonts and everything else you see. If you turn it on here, this device's look goes first", d.look.on) { sync.turn(d.called, \.look, $0) }
                }
            }
            add
            Words(t("You can unsync a device at any time. Everything goes straight from one of your devices to the other, encrypted, and never to a server.")).padding(.top, 4)
            Words(t("An iPhone only syncs while Yield is open or playing. It catches up as soon as you open it."))
        }
        .animation(.smooth(duration: 0.3), value: sync.devices.count)
        .onAppear { sync.look() }
        .onDisappear { sync.close() }
    }

    private var add: some View {
        Board("Add a device") {
            switch sync.step {
            case .picked(let w): waits(tf("Asking {0}…", w.name), "")
            case .met(let w, let n): waits(tf("Waiting for a yes on {0}", w.name), t("It has to show the same number:")); number(n)
            default:
                waits(t("Looking for your devices…"), t("Open Yield on the other one and go to Settings, Device Sync. Both have to be in the same Wi-Fi"))
                ForEach(sync.near.filter { n in !sync.devices.contains { sync.up.contains($0.called) && $0.name == n.who.name && $0.system == n.who.system } }) { d in
                    SetRow(Sync.icon(d.who.system), d.who.name, called(d.who.system)) { Pill(t("Sync"), strong: true, high: 36, size: 13.5) { sync.pick(d) } }
                }
                DoRow("gear", "Yield has to be allowed into your network", t("In the iPhone's Settings, under Apps, Yield, Local Network")) { app.browse(UIApplication.openSettingsURLString) }
            }
        }
    }

    /// A line with a wheel that turns, as long as something is waited for.
    private func waits(_ title: String, _ about: String) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ProgressView().frame(width: 26).padding(.trailing, 13).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(type(15.5, 600)).foregroundStyle(p.text); if !about.isEmpty { Text(about).font(type(12.8)).lineSpacing(1.5).foregroundStyle(p.subtle) } }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 17).padding(.trailing, 16).padding(.vertical, 13)
    }
    private func number(_ n: String) -> some View {
        Text(n).font(type(36, 800, wide: 1.1)).monospacedDigit().foregroundStyle(p.text).frame(maxWidth: .infinity).frame(height: 66).background(p.raised, in: .rect(cornerRadius: 16, style: .continuous)).padding(.horizontal, 14).padding(.vertical, 12).accessibilityLabel(n)
    }
    private func answers(_ yes: String, _ no: String, _ act: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 10) { Pill(t(no), wide: true) { withAnimation(.smooth) { act(false) } }; Pill(t(yes), strong: true, wide: true) { withAnimation(.smooth) { act(true) } } }.padding(14)
    }
}

// MARK: - the player of another device

/// Opens the player of a device that's there. With several there's a list of them, and with none it says how to get one.
struct DevicesButton<L: View>: View {
    @ViewBuilder let label: L
    var body: some View {
        let all = sync.players
        if all.count > 1 {
            Menu { ForEach(all) { d in Button { app.sheet = .remote(d.called) } label: { Text(d.name); Text(sync.there[d.called]?.song?.title ?? t("Nothing is playing there")); Image(systemName: Sync.icon(d.system)) } } } label: { label }.accessibilityLabel(t("Devices"))
        } else {
            Button {
                if let d = all.first { app.sheet = .remote(d.called) } else { app.offer(t("No device is connected. Sync one in Settings, Device Sync")) { app.go(.setting("sync"), name: t("Device Sync")) } }
            } label: { label }.accessibilityLabel(t("Devices"))
        }
    }
}

/// What's on there, and everything to do with it. What's tapped here happens there.
struct RemoteSheet: View {
    let called: String
    @State private var skips = (0, 0)
    @Environment(\.look) private var p

    var body: some View {
        let now = sync.there[called], here = sync.up.contains(called)
        Drawer(sync.devices.first { $0.called == called }?.name ?? "", now?.song == nil ? t("Nothing is playing there") : "") {
            if let now, let s = now.song { VStack(spacing: 0) { head(now, s); RemoteSeek(now: now) { to in guess { $0.at = to }; order("seek", obj(["at": to])) }.padding(.top, 14); keys(now); volume(now); queue(now) }.padding(.horizontal, SIDE) }
        }
        .task(id: here) { if !here { try? await Task.sleep(for: .seconds(1.5)); if !Task.isCancelled, !sync.up.contains(called) { app.sheet = nil } } }
    }
    private func order(_ what: String, _ more: Json = obj([:])) { sync.order(called, what, more) }
    private func guess(_ f: (inout Sync.Now) -> Void) { sync.guess(called, f) }

    private func head(_ now: Sync.Now, _ s: Track) -> some View {
        HStack(spacing: 14) {
            Cover(url: now.cover, px: 300).frame(width: 92, height: 92).clipShape(.rect(cornerRadius: 18, style: .continuous))
            VStack(alignment: .leading, spacing: 2) { Moving(s.title, type(20, 700, wide: 1.08), p.text); Moving(s.artist, type(15), p.subtle) }
            Spacer(minLength: 0)
            Button { guess { $0.liked.toggle() }; order("like", obj(["key": s.key])) } label: {
                Image(systemName: now.liked ? "heart.fill" : "heart").font(.system(size: 21, weight: .semibold)).foregroundStyle(now.liked ? p.accent : p.text).contentTransition(.symbolEffect(.replace)).frame(width: 42, height: 44).contentShape(.rect)
            }
            .buttonStyle(.press(0.85)).sensoryFeedback(.impact(weight: .medium), trigger: now.liked).accessibilityLabel(t(now.liked ? "Remove from Liked Songs" : "Add to Liked Songs"))
            // (With the library alike on both, the lists are the same ones. It's still the other one that does it.)
            Menu { ForEach(now.lists, id: \.id) { l in Button(l.name) { order("keep", obj(["list": l.id])) } } } label: { Image(systemName: "text.badge.plus").font(.system(size: 19, weight: .semibold)).foregroundStyle(p.text).frame(width: 40, height: 44).contentShape(.rect) }
                .accessibilityLabel(t("Add to playlist"))
        }
        .padding(.top, 8)
    }

    private func keys(_ now: Sync.Now) -> some View {
        GlassEffectContainer(spacing: 16) {
            HStack(spacing: 0) {
                small(now.shuffle == 2 ? "sparkles" : "shuffle", t("Shuffle"), now.shuffle > 0) { guess { $0.shuffle = $0.shuffle == 0 ? 1 : 0 }; order("shuffle") }
                Spacer(minLength: 0)
                Button { skips.0 += 1; order("previous") } label: { SkipSign(back: true, n: skips.0, size: 27, color: p.text).modifier(Drop(size: 58, more: 13, trigger: skips.0)) }.buttonStyle(.press(p.glass ? 1 : 0.86)).accessibilityLabel(t("Previous"))
                Spacer(minLength: 0)
                Button { guess { $0.playing.toggle() }; order("toggle") } label: { PlaySign(on: now.playing, size: 42, color: app.set.plainPlay ? p.text : p.onAccent).modifier(Drop(size: 78, more: 17, trigger: now.playing, tint: app.set.plainPlay ? nil : p.accent)) }
                    .buttonStyle(.press(app.set.plainPlay && p.glass ? 1 : 0.92)).sensoryFeedback(.impact(weight: .medium), trigger: now.playing).accessibilityLabel(t(now.playing ? "Pause" : "Play"))
                Spacer(minLength: 0)
                Button { skips.1 += 1; order("next") } label: { SkipSign(n: skips.1, size: 27, color: p.text).modifier(Drop(size: 58, more: 13, trigger: skips.1)) }.buttonStyle(.press(p.glass ? 1 : 0.86)).accessibilityLabel(t("Next"))
                Spacer(minLength: 0)
                small(now.repeats == 2 ? "repeat.1" : "repeat", t("Repeat"), now.repeats > 0) { guess { $0.repeats = ($0.repeats + 1) % 3 }; order("repeat") }
            }
        }
        .frame(height: 84).padding(.top, 2)
    }
    private func small(_ icon: String, _ label: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).font(.system(size: 17, weight: .bold)).foregroundStyle(on ? p.accent : p.text.opacity(0.6)).contentTransition(.symbolEffect(.replace)).frame(width: 44, height: 40).contentShape(.rect) }
            .buttonStyle(.press(0.84)).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func volume(_ now: Sync.Now) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill").font(.system(size: 12)).foregroundStyle(p.subtle)
            Rail(part: now.volume, color: p.text.opacity(0.8), jumps: false) { _ in } done: { to in guess { $0.volume = to }; order("volume", obj(["to": to])) }
            Image(systemName: "speaker.wave.3.fill").font(.system(size: 12)).foregroundStyle(p.subtle)
        }
        .padding(.top, 10).accessibilityElement().accessibilityLabel(t("Volume")).accessibilityValue("\(Int(now.volume * 100)) %")
        .accessibilityAdjustableAction { let to = (now.volume + ($0 == .increment ? 0.0625 : -0.0625)).clamped(0, 1); guess { $0.volume = to }; order("volume", obj(["to": to])) }
    }

    @ViewBuilder private func queue(_ now: Sync.Now) -> some View {
        if !now.queue.isEmpty {
            Text(t("Queue")).font(type(18, 700, wide: 1.06)).foregroundStyle(p.text).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 20).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
            LazyVStack(spacing: 0) {
                ForEach(now.queue) { n in
                    HStack(spacing: 0) {
                        Button { order("go", place(n)) } label: {
                            HStack(spacing: 13) {
                                SongCover(song: n.song).frame(width: 46, height: 46).clipShape(.rect(cornerRadius: 11, style: .continuous))
                                VStack(alignment: .leading, spacing: 1) { Text(n.song.title).font(type(15.5, 600)).foregroundStyle(p.text); Text(n.song.artist).font(type(13)).foregroundStyle(p.subtle) }.lineLimit(1)
                                Spacer(minLength: 8)
                            }
                            .frame(height: 60).contentShape(.rect)
                        }
                        .buttonStyle(.press(0.98)).accessibilityLabel("\(n.song.title), \(n.song.artist)")
                        Button { order("take", place(n)) } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.faint).frame(width: 36, height: 44).contentShape(.rect) }.buttonStyle(.press(0.84)).accessibilityLabel(t("Take it out of the queue"))
                    }
                }
            }
        }
    }
    private func place(_ n: Sync.Next) -> Json { obj(["queued": n.queued, "at": n.at]) }
}

/// Where the song is, over there.
private struct RemoteSeek: View {
    let now: Sync.Now, go: (Double) -> Void
    @State private var held: Double?
    @Environment(\.look) private var p
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.2, paused: !now.playing || held != nil)) { c in
            let long = now.length, at = held.map { $0 * long } ?? now.position(c.date)
            VStack(spacing: 5) {
                Rail(part: long > 0 ? at / long : 0, color: p.accent, jumps: true) { held = $0 } done: { held = nil; go($0 * long) }
                HStack { Text(clock(at)); Spacer(); Text("-\(clock(max(long - at, 0)))") }.font(type(12.5, 600)).monospacedDigit().foregroundStyle(p.subtle)
            }
        }
        .accessibilityElement().accessibilityLabel(t("Position")).accessibilityValue(clock(now.position(Date()))).accessibilityAdjustableAction { go((now.position(Date()) + ($0 == .increment ? 10 : -10)).clamped(0, max(now.length, 0))) }
    }
}

/// A line that's pulled: it gets thicker under the finger, and only says where it is when it's let go of.
private struct Rail: View {
    let part: Double, color: Color
    /// Whether a tap goes there, too.
    let jumps: Bool
    let moves: (Double) -> Void, done: (Double) -> Void
    @State private var at: Double?
    @State private var start: Double?
    @Environment(\.look) private var p
    init(part: Double, color: Color, jumps: Bool, moves: @escaping (Double) -> Void, done: @escaping (Double) -> Void) { self.part = part; self.color = color; self.jumps = jumps; self.moves = moves; self.done = done }
    var body: some View {
        GeometryReader { g in
            let w = max(g.size.width, 1), high: CGFloat = start != nil ? 12 : 6.5
            ZStack(alignment: .leading) { Capsule().fill(p.rail); Capsule().fill(color).frame(width: max(w * (at ?? part).clamped(0, 1), high)) }.clipShape(.capsule).frame(height: high).frame(maxHeight: .infinity).contentShape(Rectangle().inset(by: -8))
                .gesture(DragGesture(minimumDistance: jumps ? 0 : 3).onChanged { d in
                    if start == nil { withAnimation(.spring(duration: 0.3, bounce: 0.3)) { start = part } }
                    if abs(d.translation.width) > 3 { let v = (start! + d.translation.width / w).clamped(0, 1); at = v; moves(v) }
                }.onEnded { d in
                    let to = at ?? (jumps && abs(d.translation.height) < 20 ? (d.location.x / w).clamped(0, 1) : nil)
                    withAnimation(.spring(duration: 0.35, bounce: 0.2)) { start = nil }
                    at = nil
                    if let to { done(to) }
                })
        }
        .frame(height: 26)
    }
}
