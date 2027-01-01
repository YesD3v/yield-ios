// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI
import UniformTypeIdentifiers

private func picture(_ system: String) -> String { ["android", "ios"].contains(system) ? "iphone" : "desktopcomputer" }
private func called(_ system: String) -> String { switch system { case "windows": t("Windows PC"); case "linux": t("Linux PC"); case "android": t("Android phone"); case "ios": t("iPhone"); default: "" } }

/// Settings, Your data: everything taken along to another device, or here.
struct CarryPage: View {
    @State private var opening = false
    @State private var saving = false
    @State private var file = DataFile()
    /// It has been looking for a while, and there's nobody.
    @State private var late = false
    @Environment(\.look) private var p

    var body: some View {
        Group {
            about
            wifi
            if shown { asFile }
            Words(t("The songs themselves aren't sent, only which ones they are. Neither are accounts, folders, speakers and your proxy.")).padding(.top, 4)
        }
        .animation(.smooth(duration: 0.3), value: kind)
        .onDisappear { carry.left() }
        .task(id: alone) { late = false; if alone > 0 { try? await Task.sleep(for: .seconds(alone)); if !Task.isCancelled { withAnimation(.smooth) { late = true } } } }
        .fileExporter(isPresented: $saving, document: file, contentType: .json, defaultFilename: "Yield \(Store.now().prefix(10))") { r in
            if case .success = r { app.done(t("Saved. Open it in Yield on any device")) } else if case .failure(let e) = r { app.fail(t("The file couldn't be written"), e) }
        }
        .fileImporter(isPresented: $opening, allowedContentTypes: [.json, .data]) { r in if case .success(let u) = r { carry.open(u) } }
    }

    /// After how many seconds without anybody it's said what may be in the way. (Whoever waits is found once the other one looks: that can take a while.)
    private var alone: Int { switch carry.step { case .looking(let all): all.isEmpty ? 8 : 0; case .waiting: 25; default: 0 } }
    /// While something is asked there's only that.
    private var shown: Bool { switch carry.step { case .asked, .opened: false; default: true } }
    private var kind: Int { switch carry.step { case .rest: 0; case .looking(let all): 1 + all.count; case .picked: 30; case .met: 31; case .sending: 32; case .sent: 33; case .waiting: 34; case .asked: 35; case .getting: 36; case .opened: 37; case .here: 38; case .failed: 39 } }

    // MARK: what's asked, and what came of it

    @ViewBuilder private var about: some View {
        switch carry.step {
        case .opened(let o):
            Board("In this file") {
                SetRow(picture(o.who.system), o.who.name.some ?? t("Yield's data"), [called(o.who.system), o.made].filter { !$0.isEmpty }.joined(separator: " · "))
                what(o.what)
                wanted
                answers("Add to Yield", "Cancel")
            }
        case .here(let new):
            Board("Everything is here") {
                SetRow("checkmark.circle", t(new.isEmpty ? "You had all of it already" : "This is new"), new.isEmpty ? "" : t("What was here before stayed"))
                what(new)
                answers("Done", "Undo")
            }
        case .failed(let why):
            Board("That didn't work") { SetRow("exclamationmark.circle", why, t("Nothing was changed. You can try again")) { Pill("OK", high: 36, size: 13.5) { carry.answer(false) } } }
        default: EmptyView()
        }
    }

    private var wifi: some View {
        Board("Over your Wi-Fi") {
            switch carry.step {
            case .looking(let all):
                waits(t("Looking for your other device…"), t("Open Yield there, go to Settings, Your data, and press Receive. Both have to be in the same Wi-Fi"))
                ForEach(all) { d in SetRow(picture(d.who.system), d.who.name, called(d.who.system)) { Pill(t("Send"), strong: true, high: 36, size: 13.5) { carry.pick(d) } } }
                if late { inTheWay }
            case .picked(let w): waits(tf("Connecting to {0}…", w.name), "")
            case .met(let w, let n): waits(tf("Waiting for a yes on {0}", w.name), t("It has to show the same number:")); number(n)
            case .sending(let w, let part): SetRow(picture(w.system), tf("Sending everything to {0}", w.name)); progress(part)
            case .getting(let w, let part): SetRow(picture(w.system), tf("Getting everything from {0}", w.name)); progress(part)
            case .sent(let w): SetRow("checkmark.circle", tf("Everything is on {0} now", w.name), t("What's here stays as it is")) { Pill(t("Done"), high: 36, size: 13.5) { carry.answer(true) } }
            case .waiting: waits(tf("Waiting as “{0}”", Carry.me.name), t("Open Yield on the other device, go to Settings, Your data, and press Send. You're asked before anything is taken over")); if late { inTheWay }
            case .asked(let w, let n, let all):
                SetRow(picture(w.system), tf("{0} wants to send you everything", w.name), t("Only say yes if that's your device, and if it shows the same number:"))
                number(n)
                what(all)
                wanted
                answers("Allow", "Decline")
            default:
                SetRow("arrow.up.circle", t("Send everything"), t("To a PC or phone of yours where Yield waits for it")) { Pill(t("Send"), high: 36, size: 13.5) { carry.send() } }
                SetRow("arrow.down.circle", t("Receive everything"), t("From a PC or phone of yours. You're asked before anything is taken over")) { Pill(t("Receive"), high: 36, size: 13.5) { carry.receive() } }
            }
        }
    }

    @ViewBuilder private var inTheWay: some View {
        Words(t("Nothing yet? Some guest networks keep devices apart, and a firewall may block port 48317: then use a file."))
        DoRow("gear", "Yield has to be allowed into your network", t("In the iPhone's Settings, under Apps, Yield, Local Network")) { app.browse(UIApplication.openSettingsURLString) }
    }

    private var asFile: some View {
        Board("As a file") {
            SetRow("doc.badge.arrow.up", t("Save everything as a file"), t("One JSON file with your library, history and settings. It says what you listen to, so keep it to yourself")) { Pill(t("Save"), high: 36, size: 13.5) { carry.save { file = DataFile(data: $0); saving = true } } }
            SetRow("folder", t("Open a saved file"), t("What's here stays, and what's new is added")) { Pill(t("Open"), high: 36, size: 13.5) { opening = true } }
        }
    }

    // MARK: pieces

    /// A line with a wheel that turns, as long as something is waited for.
    private func waits(_ title: String, _ about: String) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ProgressView().frame(width: 26).padding(.trailing, 13).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(type(15.5, 600)).foregroundStyle(p.text); if !about.isEmpty { Text(about).font(type(12.8)).lineSpacing(1.5).foregroundStyle(p.subtle) } }.frame(maxWidth: .infinity, alignment: .leading)
            Pill(t("Stop"), high: 36, size: 13.5) { carry.stop() }.padding(.leading, 12)
        }
        .padding(.leading, 17).padding(.trailing, 16).padding(.vertical, 13)
    }
    /// The number both show, large enough to compare it across the table.
    private func number(_ n: String) -> some View {
        Text(n).font(type(36, 800, wide: 1.1)).monospacedDigit().foregroundStyle(p.text).frame(maxWidth: .infinity).frame(height: 66).background(p.raised, in: .rect(cornerRadius: 16, style: .continuous)).padding(.horizontal, 14).padding(.bottom, 12).accessibilityLabel(n)
    }
    /// What's in a package, one below the other, with how much of it.
    private func what(_ all: [Pack.Count]) -> some View {
        VStack(spacing: 7) {
            ForEach(all) { c in
                HStack { Text(t(c.name)).font(type(14)).foregroundStyle(p.subtle); Spacer(); if c.name == "Settings and look" { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(p.accent) } else { Text(thousands(c.n)).font(type(14, 700)).foregroundStyle(p.text) } }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, all.isEmpty ? 0 : 12)
    }
    private var wanted: some View { SwitchRow("paintpalette", "Include settings and look", "Replaces the ones here", carry.withSettings) { carry.withSettings = $0 } }
    private func answers(_ yes: String, _ no: String) -> some View { HStack(spacing: 10) { Pill(t(no), wide: true) { carry.answer(false) }; Pill(t(yes), strong: true, wide: true) { carry.answer(true) } }.padding(14) }
    private func progress(_ part: Double) -> some View {
        GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(p.raised); Capsule().fill(p.accent).frame(width: max(g.size.width * part.clamped(0, 1), 6)) } }.frame(height: 6).padding(.leading, 56).padding(.trailing, 18).padding(.bottom, 16).animation(.smooth(duration: 0.2), value: part)
    }
}

/// Everything as a file, for the phone's own way to save one.
struct DataFile: FileDocument {
    static let readableContentTypes = [UTType.json]
    var data = Data()
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Settings, Connection: which way Yield reaches YouTube and everybody else.
struct ConnectionPage: View {
    @State private var text = app.set.proxy
    @State private var busy = false
    /// What came of the test.
    @State private var told: (good: Bool, words: String)?
    @Environment(\.look) private var p

    var body: some View {
        let s = app.set
        Board {
            PickRow("globe", "Connection method", s.proxyMode == "none" ? "Whatever the phone's network says, no proxy is used" : s.proxyMode == "own" ? "YouTube, covers, lyrics and the rest are asked through the one below" : "If your Wi-Fi or mobile network has a proxy, Yield uses it too",
                s.proxyMode, [("system", t("Same as the phone")), ("none", t("Directly")), ("own", t("Through a proxy"))]) { v in withAnimation(.smooth) { app.change { $0.proxyMode = v } }; told = nil }
            if s.proxyMode == "own" {
                address
                ChoiceRow("square.3.layers.3d", "Use the proxy for", "With only YouTube, covers from elsewhere, lyrics and imports go straight", s.proxyOnlyYoutube ? "youtube" : "all", [("all", "Everything"), ("youtube", "Only YouTube")]) { v in app.change { $0.proxyOnlyYoutube = v == "youtube" } }
            }
        }
        Board("With a VPN") { Words(t("There's nothing to set: Yield goes through a VPN like everything else on this phone, Cloudflare's WARP and One too. YouTube trusts many of their addresses less, because thousands of people share one. If it wants a sign-in or songs don't start, switch the VPN off for a moment, or pick another place in it.")) }
    }

    private var address: some View {
        let good = Way.parse(text) != nil
        let hint = text.isBlank ? "http and socks5 work. With a name and password: http://name:password@address:port" : !good ? "That isn't an address with a port, like 127.0.0.1:8080" : busy ? "Asking YouTube through it…" : text.trimmed != app.set.proxy ? "Not in use yet" : "In use"
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                Image(systemName: "link").font(.system(size: 16, weight: .semibold)).foregroundStyle(p.subtle)
                TextField("socks5://127.0.0.1:1080", text: $text).font(type(16)).textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go).onSubmit { if good { use() } }.onChange(of: text) { told = nil }.accessibilityLabel(t("Proxy"))
                if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(p.subtle) }.accessibilityLabel(t("Clear")) }
            }
            .padding(.leading, 16).padding(.trailing, 14).frame(height: 50).background(p.raised, in: .capsule)
            Text(told?.words ?? t(hint)).font(type(13.2)).lineSpacing(2).foregroundStyle(told.map { $0.good ? p.accent : .red } ?? p.subtle).padding(.horizontal, 5)
            Pill(t("Use and test it"), strong: true, wide: true) { use() }.only(good && !busy)
        }
        .padding(14)
    }

    private func use() {
        let at = text.trimmed
        app.change { $0.proxy = at }
        busy = true
        told = nil
        app.work({ try await Net.alive() }) { r in
            if app.set.proxy != at { return }
            busy = false
            switch r {
            case .success(let ms): told = (true, tf("It works: YouTube answered in {0} ms", ms))
            case .failure(let e): Store.log("proxy: \(said(e))"); told = (false, t("Nothing came back through it. Is the address right, and is the proxy running?"))
            }
        }
    }
}
