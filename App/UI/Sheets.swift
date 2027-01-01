// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import PhotosUI
import SwiftUI

/// As tall as a sheet gets while it's still made of glass.
private let TALL = PresentationDetent.fraction(0.92)

/// Everything that slides up from the lower edge. `over`: what it lies on, the pages (0), the player (1) or the player on the whole screen (2).
struct Sheets: ViewModifier {
    let over: Int
    func body(content: Content) -> some View {
        let here = over == (app.full ? 2 : app.player ? 1 : 0), inPlayer = over > 0
        content.sheet(item: Binding(get: { here ? app.sheet : nil }, set: { if here { app.sheet = $0 } })) { s in
            Group {
                switch s {
                case .words: Drawer(t("Lyrics")) { LyricsRows() }.presentationDetents([.medium, TALL])
                case .sound: SoundSheet().presentationDetents([.medium, TALL])
                case .update: UpdateSheet().presentationDetents([.fraction(0.86)])
                case .review: ReviewSheet().presentationDetents([TALL])
                case .devices: DevicesSheet().presentationDetents([.medium, TALL])
                case .buttons: ButtonsSheet().presentationDetents([.medium, TALL])
                case .sections: SectionsSheet().presentationDetents([.height(480)])
                case .credits(let s): Drawer(t("Credits")) { Credits(song: s) }.presentationDetents([.medium, TALL])
                case .editor(let e): EditorSheet(e: e).presentationDetents([.fraction(0.76)])
                case .wrong(let w): WrongSheet(w: w).presentationDetents([.medium, TALL])
                case .theme(let th): ThemeSheet(old: th).presentationDetents([.fraction(0.76)])
                }
            }
            .presentationDragIndicator(.visible).presentationBackgroundInteraction(.disabled).environment(\.look, (inPlayer ? theme.dark : theme.bright).onPlate).preferredColorScheme(inPlayer ? .dark : nil)
        }
    }
}

/// A sheet with a name at its top, and what it's for under it. `done`: it's kept with a button of its own.
struct Drawer<C: View>: View {
    let title: String
    var about = "", done: (() -> Void)?, ready = true
    @ViewBuilder let content: C
    @Environment(\.look) private var p
    init(_ title: String, _ about: String = "", ready: Bool = true, done: (() -> Void)? = nil, @ViewBuilder content: () -> C) { self.title = title; self.about = about; self.ready = ready; self.done = done; self.content = content() }
    var body: some View {
        NavigationStack {
            ScrollView { VStack(spacing: 0) { content }.padding(.bottom, 30) }.scrollDismissesKeyboard(.interactively).toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) { VStack(spacing: 0) { Text(title).font(type(16.5, 700)).foregroundStyle(p.text); if !about.isEmpty { Text(about).font(type(12)).foregroundStyle(p.subtle).lineLimit(1) } } }
                    ToolbarItem(placement: .cancellationAction) { Button { app.sheet = nil } label: { Image(systemName: "xmark") }.accessibilityLabel(t("Close")) }
                    if let done { ToolbarItem(placement: .confirmationAction) { Button(action: done) { Image(systemName: "checkmark") }.disabled(!ready).tint(p.accent).accessibilityLabel(t("Done")) } }
                }
        }
    }
}

/// Speed, pitch, effects and the equalizer, for the player.
private struct SoundSheet: View {
    @State private var at = "fx"
    var body: some View {
        NavigationStack {
            ScrollView { VStack(spacing: 0) { JustThis(); if at == "fx" { SoundRows().transition(.opacity) } else { EqualizerBoard().transition(.opacity) } }.padding(.bottom, 30) }.toolbarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .principal) { Segments([("fx", t("Speed and effects")), ("eq", t("Equalizer"))], at) { at = $0 }.frame(width: 300) } }
        }
    }
}

// MARK: - the library's sections

/// Each can be switched off, and held to move it to another place.
private struct SectionsSheet: View {
    @Environment(\.look) private var p
    var body: some View {
        NavigationStack {
            List {
                ForEach(app.set.libraryAll, id: \.self) { k in
                    if let s = SECTS.first(where: { $0.0 == k }) {
                        let on = app.set.librarySections.contains(k)
                        Button { app.change { if on { $0.librarySections.removeAll { $0 == k } } else { $0.librarySections.append(k) } } } label: { HStack(spacing: 14) { Check(on: on); Image(systemName: s.1).font(.system(size: 18, weight: .medium)).foregroundStyle(p.accent).frame(width: 28); Text(t(s.2)).font(type(17, 600)).foregroundStyle(p.text); Spacer() }.contentShape(.rect) }.buttonStyle(.plain).listRowBackground(Color.clear)
                    }
                }
                .onMove { a, b in app.change { $0.libraryAll.move(fromOffsets: a, toOffset: b) } }
            }
            .environment(\.editMode, .constant(.active)).scrollContentBackground(.hidden).contentMargins(.top, 4, for: .scrollContent).toolbarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { Text(t("Edit sections")).font(type(16.5, 700)) }; ToolbarItem(placement: .confirmationAction) { Button { app.sheet = nil } label: { Image(systemName: "checkmark") }.accessibilityLabel(t("Done")) } }
        }
    }
}

// MARK: - the player's buttons

/// What each of them looks like, and what it's called.
let PLAYER_BUTTONS: [String: (icon: String, name: String)] = [
    "lyrics": ("quote.bubble", "Lyrics"), "sound": ("slider.horizontal.3", "Speed and effects"), "speakers": ("airplayaudio", "Speakers and headphones"), "devices": ("desktopcomputer", "Devices"), "sleep": ("moon", "Sleep timer"), "queue": ("list.bullet", "Queue"),
    "full": ("arrow.up.left.and.arrow.down.right", "Full screen"), "playlist": ("text.badge.plus", "Add to playlist"), "radio": ("dot.radiowaves.left.and.right", "Start radio"), "download": ("arrow.down.circle", "Download"), "share": ("square.and.arrow.up", "Share"),
]
/// The ones in the bar can be held to move them; a tap puts one in, or takes it out.
private struct ButtonsSheet: View {
    @Environment(\.look) private var p
    var body: some View {
        let on = app.set.playerButtons, off = Settings.BUTTONS.filter { !on.contains($0) }
        NavigationStack {
            List {
                Section { ForEach(on, id: \.self) { k in row(k, true) }.onMove { a, b in app.change { $0.playerButtons.move(fromOffsets: a, toOffset: b) } } } header: { head("In the player") }
                if !off.isEmpty { Section { ForEach(off, id: \.self) { k in row(k, false).moveDisabled(true) } } header: { head("More buttons") } }
            }
            .environment(\.editMode, .constant(.active)).scrollContentBackground(.hidden).contentMargins(.top, 4, for: .scrollContent).toolbarTitleDisplayMode(.inline).animation(.smooth(duration: 0.3), value: on)
            .toolbar { ToolbarItem(placement: .principal) { Text(t("Buttons in the player")).font(type(16.5, 700)) }; ToolbarItem(placement: .confirmationAction) { Button { app.sheet = nil } label: { Image(systemName: "checkmark") }.accessibilityLabel(t("Done")) } }
        }
    }
    private func head(_ s: String) -> some View { Text(t(s)).font(type(14, 700)).foregroundStyle(p.subtle).textCase(nil) }
    private func row(_ k: String, _ on: Bool) -> some View {
        let b = PLAYER_BUTTONS[k] ?? ("questionmark", k)
        return Button {
            if on { app.change { $0.playerButtons.removeAll { $0 == k } } }
            else if app.set.playerButtons.count >= Settings.MOST_BUTTONS { app.tell(tf("{0} buttons fit at most. Take one out first", Settings.MOST_BUTTONS)) }
            else { app.change { $0.playerButtons.append(k) } }
        } label: { HStack(spacing: 14) { Check(on: on); Image(systemName: b.icon).font(.system(size: 18, weight: .medium)).foregroundStyle(p.accent).frame(width: 28); Text(t(b.name)).font(type(17, 600)).foregroundStyle(p.text); Spacer() }.contentShape(.rect) }
            .buttonStyle(.plain).listRowBackground(Color.clear).accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - a playlist

private struct EditorSheet: View {
    let e: Editor
    @State private var photo: PhotosPickerItem? = nil
    @Environment(\.look) private var p
    var body: some View {
        @Bindable var e = e
        Drawer(t(e.of == nil ? "New playlist" : "Edit playlist"), e.of == nil && !e.songs.isEmpty ? app.many(e.songs.count) : "", done: { app.keep(e) }) {
            let url = e.url(e.at)
            ZStack {
                Cover(url: url, px: 544, words: false).overlay { if url.hasPrefix("wave:"), app.set.listNames, !e.name.isBlank { CoverLetters(text: e.name, own: true) } }.frame(width: 204, height: 204).clipShape(.rect(cornerRadius: 24, style: .continuous)).id(url).transition(.scale(scale: 0.92).combined(with: .opacity))
                PhotosPicker(selection: $photo, matching: .images) { Image(systemName: "photo").font(.system(size: 18, weight: .semibold)).foregroundStyle(p.onAccent).frame(width: 46, height: 46).plate(.circle, p, tint: p.accent, touch: true) }.offset(x: 98, y: 92).accessibilityLabel(t("Your own picture"))
            }
            .padding(.top, 16).padding(.bottom, 24)
            // Every cover there is to pick from.
            ScrollView(.horizontal) {
                HStack(spacing: 9) { ForEach(0..<e.count, id: \.self) { i in Button { withAnimation(.smooth(duration: 0.3)) { e.at = i } } label: { Cover(url: e.url(i), px: 160, words: false).frame(width: 56, height: 56).clipShape(.rect(cornerRadius: 13, style: .continuous)).padding(4).overlay { RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(p.accent, lineWidth: e.at == i ? 2.4 : 0) } }.buttonStyle(.press(0.9)).accessibilityLabel(t("Cover")) } }.padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            // The colors of Yield's own.
            HStack { ForEach(Presets.HUES, id: \.self) { h in Button { withAnimation(.smooth(duration: 0.3)) { e.hue = h } } label: { Circle().fill(h < 0 ? Color(white: 0.6) : Color(hsl(h, 0.72, 0.62))).padding(e.hue == h ? 4 : 0).overlay { Circle().strokeBorder(p.text, lineWidth: e.hue == h ? 2 : 0) }.frame(width: 28, height: 28) }.buttonStyle(.press(0.85)).frame(maxWidth: .infinity).accessibilityLabel(t("Color")) } }.padding(.horizontal, 16).padding(.vertical, 14).only(e.at >= e.pictures.count)
            VStack(spacing: 10) {
                TextField(t("Name"), text: $e.name).font(type(19, 600)).frame(height: 52).plate(.capsule, p)
                TextField(t("Description"), text: $e.about, axis: .vertical).font(type(15)).lineLimit(1...4).padding(.horizontal, 18).padding(.vertical, 13).plate(.rect(cornerRadius: 24, style: .continuous), p)
            }
            .multilineTextAlignment(.center).foregroundStyle(p.text).padding(.horizontal, 16)
        }
        .onChange(of: photo) { _, i in keepPicture(i, "list") { e.pictures.insert($0, at: 0); withAnimation { e.at = 0 } } }
        .onChange(of: e.name) { if $1.count > 80 { e.name = String($1.prefix(80)) } }
    }
}

/// A picture somebody picked is copied, so it's still there when the original is gone.
@MainActor func keepPicture(_ i: PhotosPickerItem?, _ name: String, _ then: @escaping @MainActor (String) -> Void) {
    guard let i else { return }
    app.work({ () -> String in
        guard let d = try await i.loadTransferable(type: Data.self), let m = Pictures.decode(d, 1080) else { throw other("not a picture") }
        let n = min(m.size.width, m.size.height), f = UIGraphicsImageRendererFormat()
        f.scale = 1
        let square = UIGraphicsImageRenderer(size: CGSize(width: n, height: n), format: f).jpegData(withCompressionQuality: 0.9) { _ in m.draw(at: CGPoint(x: (n - m.size.width) / 2, y: (n - m.size.height) / 2)) }
        let file = "pictures/\(name)-\(Int(Date().timeIntervalSince1970 * 1000)).jpg", to = Store.data.appendingPathComponent(file)
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try square.write(to: to)
        return "data/\(file)"
    }) { r in switch r { case .success(let p): then(p); case .failure(let e): app.fail(t("That picture couldn't be read"), e) } }
}

// MARK: - a song's credits

private struct Credits: View {
    let song: Track
    @Environment(\.look) private var p
    var body: some View {
        let s = song
        HStack(spacing: 15) {
            SongCover(song: s, px: 360).frame(width: 90, height: 90).clipShape(.rect(cornerRadius: 18, style: .continuous))
            VStack(alignment: .leading, spacing: 2) { Text(s.title).font(type(20, 700)).foregroundStyle(p.text).lineLimit(2); Text(s.artist).font(type(14.5)).foregroundStyle(p.subtle).lineLimit(2) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.top, 12)
        Board("Artists") {
            ForEach(s.everyone, id: \.name) { a in
                Button { app.sheet = nil; app.open(a) } label: { HStack(spacing: 13) { Cover(url: app.face(a.name), px: 160).frame(width: 44, height: 44).clipShape(.circle); Text(a.name).font(type(15.5, 600)).foregroundStyle(p.text); Spacer(); Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.faint) }.padding(.horizontal, 16).padding(.vertical, 9) }.buttonStyle(.press(0.98))
            }
        }
        Board("The song") {
            if !s.album.isEmpty, s.album != "YouTube" { DoRow("square.stack", "Album", s.album) { app.sheet = nil; app.openAlbum(s) } }
            if s.duration > 0 { SetRow("clock", t("Length")) { Text(s.durationText).font(type(14.5, 600)).foregroundStyle(p.subtle) } }
            if !s.plays.isEmpty { SetRow("play", t("Played")) { Text(s.plays).font(type(14.5, 600)).foregroundStyle(p.subtle) } }
            if s.localPath == nil { DoRow("link", "Copy the link", t("To the song on the web")) { app.work({ if s.spotifyId == nil { _ = try await Yt.videoId(s) }; return Links.address(s) }) { r in if let l = try? r.get() { app.copy(l) } } } }
        }
    }
}

// MARK: - the right song

private struct Choice: View {
    let c: Candidate, song: Track, on: Bool, act: () -> Void
    @Environment(\.look) private var p
    var body: some View {
        let by = c.duration - song.duration, off = song.duration > 1 && abs(by) >= 3 ? " " + tf(by > 0 ? "({0} s longer)" : "({0} s shorter)", Int(abs(by).rounded())) : ""
        // Heard before it's chosen.
        let it = Track(title: c.title, artist: c.artists, duration: c.duration, image: c.image, youtubeId: c.id), now = deck.current?.key == it.key && deck.playing
        HStack(spacing: 12) {
            Button(action: act) {
                HStack(spacing: 12) {
                    Check(on: on)
                    Cover(url: c.image, px: 160).frame(width: 48, height: 48).clipShape(.rect(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) { Text(c.title).font(type(14.5, 700)).foregroundStyle(p.text); if c.explicit == true { Explicit() } }
                        Text([c.artists, clock(c.duration) + off, c.music ? "" : t("video")].filter { !$0.isEmpty }.joined(separator: " · ")).font(type(12.5)).foregroundStyle(p.subtle)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.press(0.98))
            Button { if now { deck.pause() } else { deck.list([it], 0) } } label: { PlaySign(on: now, size: 21, color: p.accent).frame(width: 40, height: 42).contentShape(.rect) }.buttonStyle(.press(0.85)).accessibilityLabel(t("Play"))
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }
}

private struct WrongSheet: View {
    let w: Wrong
    var body: some View {
        Drawer(t("Wrong song?"), w.song.title, ready: w.pick != nil, done: { app.choose(w) }) {
            Board { if w.busy { GhostRows(5) } else if w.choices.isEmpty { Words(t("Nothing found")) } else { ForEach(w.choices.prefix(12), id: \.id) { c in Choice(c: c, song: w.song, on: w.pick == c.id) { withAnimation(.smooth(duration: 0.2)) { w.pick = c.id } } } } }
            Words(t("Yield remembers what you pick, for this song only.")).padding(.horizontal, 10)
        }
    }
}

/// Songs an import isn't sure about, one after the other: this one, or leave it as it is.
private struct ReviewSheet: View {
    @Environment(\.look) private var p
    var body: some View {
        let all = app.doubts, left = all.filter { !$0.settled }
        Drawer(t("Is this the right song?"), tf("{0} of {1}", min(all.count - left.count + 1, all.count), all.count)) {
            if let d = left.first {
                VStack(spacing: 0) {
                    HStack(spacing: 14) {
                        SongCover(song: d.song, px: 226).frame(width: 78, height: 78).clipShape(.rect(cornerRadius: 16, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) { Text(d.song.title).font(type(18, 700)).foregroundStyle(p.text).lineLimit(2); Text(d.song.artist).font(type(14)).foregroundStyle(p.subtle).lineLimit(1); Text(d.why).font(type(12.5, 600)).foregroundStyle(p.warn).lineLimit(2) }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 20).padding(.top, 14)
                    Board { if d.choices.isEmpty { Words(t("Nothing found")) } else { ForEach(d.choices, id: \.id) { c in Choice(c: c, song: d.song, on: d.pick == c.id) { withAnimation(.smooth(duration: 0.2)) { d.pick = c.id } } } } }
                    HStack(spacing: 10) {
                        Pill(t("Ignore"), high: 50, wide: true) { withAnimation(.smooth(duration: 0.34)) { app.settle(d, nil) } }
                        Pill(t("Confirm"), "checkmark", strong: true, high: 50, wide: true) { withAnimation(.smooth(duration: 0.34)) { app.settle(d, d.pick) } }.only(d.pick != nil)
                    }
                    .padding(.horizontal, 16).padding(.top, 18)
                }
                .id(d.song.key).transition(.asymmetric(insertion: .offset(x: 70).combined(with: .opacity), removal: .offset(x: -70).combined(with: .opacity)))
            }
        }
    }
}

// MARK: - a newer version

private struct UpdateSheet: View {
    @State private var file: URL? = nil
    @State private var part: Double? = nil
    @Environment(\.look) private var p
    var body: some View {
        if let v = updates.new {
            VStack(spacing: 0) {
                Emblem.mark.fill(p.accent).frame(width: 64, height: 60).padding(.top, 40)
                Text(v.title).font(type(27, 700, wide: 1.1)).foregroundStyle(p.text).padding(.top, 18)
                if !v.tagline.isEmpty { Text(v.tagline).font(type(15)).foregroundStyle(p.text) }
                Text(updates.line).font(type(13.5)).foregroundStyle(p.subtle).padding(.top, 5)
                ScrollView { Notes(text: v.notes).padding(18) }.frame(maxHeight: .infinity).plate(.rect(cornerRadius: 26, style: .continuous), p).padding(.vertical, 18)
                Text(t("An iPhone doesn't let an app put in its own update. Do it the way Yield came onto it: with iLoader or another tool, over the one you have. Your library, playlists and settings stay as they are.")).font(type(12.8)).lineSpacing(2).foregroundStyle(p.subtle).padding(.horizontal, 10)
                VStack(spacing: 10) {
                    ForEach(updates.helpers, id: \.name) { h in Pill(tf("Open in {0}", h.name), "square.and.arrow.down", strong: true, high: 50, wide: true) { app.browse(h.link) } }
                    HStack(spacing: 10) { Pill(t("Not now"), high: 50, wide: true) { app.sheet = nil }; Pill(t("Download"), "arrow.down", strong: updates.helpers.isEmpty, high: 50, wide: true) { app.browse(v.file) } }
                    Button(t("Skip this version")) { updates.skip() }.font(type(14, 600)).foregroundStyle(p.subtle).buttonStyle(.press).padding(.vertical, 6)
                }
                .padding(.top, 14)
            }
            .multilineTextAlignment(.center).padding(.horizontal, 18).padding(.bottom, 8)
        } else { Nothing("checkmark.circle", t("You have the newest version")) }
    }
}
/// A release's news. They're Markdown: headings, bullets and **bold** are drawn; the rest is plain text.
struct Notes: View {
    let text: String
    @Environment(\.look) private var p
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array((text.some ?? t("Fixes and improvements.")).components(separatedBy: "\n").map(\.trimmed).filter { !$0.isEmpty }.enumerated()), id: \.offset) { i, l in
                let head = l.hasPrefix("#"), point = l.hasPrefix("- ") || l.hasPrefix("* "), words = String(l.drop { $0 == "#" || $0 == " " }), said = point ? String(words.dropFirst(2)) : words
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if point { Circle().fill(p.accent).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 } }
                    Text((try? AttributedString(markdown: said, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(said)).font(head ? type(l.hasPrefix("## ") ? 16.5 : 15, 700) : type(14)).lineSpacing(2.5).foregroundStyle(head ? p.text : p.subtle)
                }
                .padding(.top, i == 0 ? 0 : head ? 15 : point ? 6 : 8)
            }
        }
        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}
