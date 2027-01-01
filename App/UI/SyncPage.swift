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
                ForEach(sync.near.filter { n in !sync.devices.contains { sync.up.contains($0.called) && $0.id == n.from } }) { d in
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

// MARK: - who is controlled

/// Which device the app shows and controls: this phone, or one that's attached.
struct DevicesSheet: View {
    @Environment(\.look) private var p
    var body: some View {
        let all = sync.devices.filter(\.remote.on)
        Drawer(t("Control"), t("The whole app shows and controls the one you pick")) {
            Board {
                row("iphone", t("This phone"), deck.current?.title ?? t("Nothing is playing"), on: sync.driving == nil, there: true) { sync.drive(nil) }
                ForEach(all) { d in
                    let up = sync.up.contains(d.called)
                    row(Sync.icon(d.system), d.name, up ? sync.there[d.called]?.song?.title ?? t("Nothing is playing there") : t("Not in this network right now. It catches up when it's back"), on: sync.driving == d.called, there: up) { sync.drive(d.called) }
                }
            }
        }
    }
    private func row(_ icon: String, _ name: String, _ about: String, on: Bool, there: Bool, _ act: @escaping () -> Void) -> some View {
        Button { app.sheet = nil; act() } label: { SetRow(icon, name, about) { Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(p.accent).opacity(on ? 1 : 0) }.multilineTextAlignment(.leading).contentShape(.rect) }
            .buttonStyle(.press(0.98)).disabled(!there).opacity(there ? 1 : 0.45).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("control \(name)")
    }
}
