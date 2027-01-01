// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI
import UniformTypeIdentifiers

/// A playlist, an album, a mix, an artist, a genre: whatever was opened.
struct PageScreen: View {
    let o: Open
    @State private var past = false
    @State private var finding = false
    @State private var picking = false
    /// The picture at the top is a dark one.
    @State private var dark = false
    /// How bright it is where the name stands on it (0: dark enough for white words).
    @State private var glare: CGFloat = 0
    @FocusState private var typing: Bool
    @Environment(\.look) private var p

    private var isAlbum: Bool {
        if o.page?.kept?.kind.isAlbum == true { return true }
        switch o.place { case .album, .named: return true; case .at(let u): return u.contains("album"); case .kept(let id): return app.set.collections.first { $0.id == id }?.kind.isAlbum == true; default: return false }
    }
    private var isArtist: Bool { if let p = o.page { return p.isArtist }; switch o.place { case .artist, .namedArtist: return true; default: return false } }
    private var isBrowse: Bool { switch o.place { case .browse, .releases: true; default: false } }
    private var sign: String? { o.place == .liked ? "heart.fill" : o.place == .downloads ? "arrow.down" : o.place == .local ? "folder.fill" : nil }
    /// The buttons at the top: white on a dark picture, also when everything else is light.
    private var tint: Color { p.light && dark && !past ? .white : p.accent }
    /// The picture that goes up to the top of the screen.
    private var picture: String { isAlbum || isBrowse || sign != nil ? "" : o.page?.banner ?? o.page?.image ?? o.image ?? "" }

    var body: some View {
        let title = o.page?.title.some ?? o.name, link = o.page?.kept.flatMap { isArtist ? nil : Links.address($0) }
        ZStack(alignment: .top) {
            List {
                if isArtist { artist(title) } else if isBrowse { browse(title) } else { list(title) }
            }
            .plainList().scrollEdgeEffectHidden(!past, for: .top).ignoresSafeArea(edges: isBrowse ? [] : .top).contentMargins(.bottom, 24, for: .scrollContent).coordinateSpace(.named("page"))
            .onScrollGeometryChange(for: Int.self) { g in let y = g.contentOffset.y + g.contentInsets.top; return y < -84 ? -1 : y > (isBrowse ? 60 : 310) ? 1 : 0 } action: { _, now in
                withAnimation(.smooth(duration: 0.22)) { past = now == 1 }
            }
            if finding { field.transition(.move(edge: .top).combined(with: .opacity)) }
        }
        .task(id: app.picture(picture)) { let u = app.picture(picture); if u.isEmpty { dark = sign != nil } else if let m = await Pictures.shared.get(u, 1080) { let low = ((Pictures.bright(m, 0.62, 0.92) - 0.35) / 0.4).clamped(0, 1); dark = Pictures.bright(m, 0, 0.16) < 0.55; withAnimation(.smooth(duration: 0.42)) { glare = low * low * (3 - 2 * low) } } }
        .onChange(of: p.light && dark && !past, initial: true) { o.dark = $1 }
        .onBackdrop().navigationTitle(title).toolbarTitleDisplayMode(.inline).toolbarBackgroundVisibility(past ? .automatic : .hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) { Text(title).font(type(16, 700)).foregroundStyle(p.text).lineLimit(1).opacity(past ? 1 : 0).offset(y: past ? 0 : 8) }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if o.place == .local { Button { picking = true } label: { Image(systemName: "plus") }.accessibilityLabel(t("Add music files")) }
                if isArtist, o.page != nil { let on = news.follows(o.page?.kept?.id); Button { news.toggle(o) } label: { Image(systemName: on ? "bell.fill" : "bell").contentTransition(.symbolEffect(.replace)) }.accessibilityLabel(t("Follow")) }
                if !isArtist, (o.page?.songs.count ?? 0) > 12 { Button { withAnimation(.spring(duration: 0.4)) { finding.toggle() }; typing = finding; if !finding { o.filter = "" } } label: { Image(systemName: "magnifyingglass") }.accessibilityLabel(t("Find a song")) }
                if let link { ShareLink(item: URL(string: link)!) { Image(systemName: "square.and.arrow.up") } }
                if o.page != nil { Menu { if (o.page?.songs.count ?? 0) > 5, !isArtist { Button { withAnimation { finding = true }; typing = true } label: { Label(t("Find a song"), systemImage: "magnifyingglass") } }; Entries(app.menu(o)) } label: { Image(systemName: "ellipsis") }.accessibilityLabel(t("More")) }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio], allowsMultipleSelection: true) { r in
            guard case .success(let files) = r else { return }
            app.work({ await OwnMusic.take(files) }) { r in let n = (try? r.get()) ?? 0; app.findLocals(); if n > 0 { app.done(n == 1 ? t("1 song added") : tf("{0} songs added", n)) } }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("page")
        // (Around the bar with the buttons too.)
        .tint(tint)
    }

    private var field: some View {
        @Bindable var o = o
        return HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(p.subtle)
            TextField(t("Find a song"), text: $o.filter).font(type(16)).focused($typing).submitLabel(.done).autocorrectionDisabled()
            Button { withAnimation(.smooth(duration: 0.25)) { if o.filter.isEmpty { finding = false } else { o.filter = "" } } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(p.subtle) }.accessibilityLabel(t("Clear"))
        }
        .padding(.horizontal, 16).frame(height: 46).plate(.capsule, p).padding(.horizontal, 16).padding(.top, 6)
    }

    private func again() { app.load(o) }
    @ViewBuilder private var failed: some View { if let e = o.error, o.page == nil { Nothing(app.cutOff ? "wifi.slash" : "questionmark.circle", t("Couldn't be loaded"), e, button: t("Try again"), act: again).bare() } }

    // MARK: a list of songs

    @ViewBuilder private func list(_ title: String) -> some View {
        let page = o.page, album = isAlbum, songs = o.shown
        let mine: String? = { if case .mine(let id) = o.place { return id }; return nil }()
        Head(o: o, title: title, album: album, sign: sign, dark: dark, glare: glare).bare()
        if let page {
            let moves = mine != nil && o.sort == 0 && !o.down && o.filter.isEmpty
            ForEach(Array(songs.enumerated()), id: \.offset) { i, s in
                SongRow(s, number: album ? (o.filter.isEmpty ? i : o.songs.firstIndex(of: s) ?? i) + 1 : nil, playlist: mine, note: album && s.artist == page.subtitle ? s.durationText : nil) { stage.tapped(o.songs, o.songs.count == songs.count ? i : o.songs.firstIndex(of: s) ?? i) }
                    .bare().modifier(Wipes(song: s, from: mine))
            }
            .onMove(perform: moves ? { from, to in var all = page.songs; all.move(fromOffsets: from, toOffset: to); app.reorder(mine!, all) } : nil)
            if songs.isEmpty, !o.filter.isEmpty { Nothing("magnifyingglass", t("Nothing found")).bare() }
            if page.songs.isEmpty, page.shelves.isEmpty, !o.loading {
                if o.place == .local { Nothing("folder", t("No music files yet"), t("Add some with the plus at the top, or put them into Yield's folder in the Files app."), button: t("Add music files")) { picking = true }.bare() }
                else { Nothing(sign ?? "music.note.list", t(o.place == .liked ? "No liked songs yet" : "Nothing here yet"), t(o.place == .liked ? "Tap the heart on a song and it's kept here." : "Hold a song down anywhere to add it here.")).bare() }
            }
            ForEach(Array(page.shelves.enumerated()), id: \.offset) { i, s in ShelfView(shelf: s, key: "p\(o.number)/\(i)").bare() }
        } else if o.error != nil { failed } else {
            if let (a, b) = o.progress { Text(tf("{0} of {1} songs", a, b)).font(type(13, 600)).foregroundStyle(p.subtle).padding(.leading, SIDE).padding(.bottom, 8).bare() }
            GhostRows(8, number: album).bare()
        }
    }

    // MARK: rows of tiles

    @ViewBuilder private func browse(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 3) { Heading(title, 32); if let s = o.page?.subtitle.some { Text(t(s)).font(type(14.5)).foregroundStyle(p.subtle) } }.padding(.horizontal, SIDE).padding(.top, 4).bare()
        if let page = o.page {
            if !page.about.isEmpty { Nothing("bell", "", page.about).bare() }
            shelves(page)
        } else if o.error != nil { failed } else { VStack { GhostShelf(); GhostShelf() }.bare() }
    }
    private func shelves(_ page: Page) -> some View {
        ForEach(Array(page.shelves.enumerated()), id: \.offset) { i, s in
            ShelfView(shelf: s, key: "p\(o.number)/\(i)") { app.moreTiles(o.asked, s) { new in if o.page?.shelves[safe: i]?.title == s.title { o.page?.shelves[i] = new } } }.bare()
        }
    }

    // MARK: an artist

    @ViewBuilder private func artist(_ name: String) -> some View {
        let page = o.page
        ZStack(alignment: .bottomLeading) {
            Melting(high: 420, dark: dark, glare: glare) { Cover(url: page?.banner ?? page?.image ?? o.image, px: 1080, under: 544) }
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(type(name.count > 18 ? 32 : 42, 700, wide: 1.18)).tracking(-0.4).foregroundStyle(p.text).lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                if let page {
                    Text(inWords(page.subtitle)).font(type(14.5)).foregroundStyle(p.subtle).padding(.top, 4)
                    if !page.songs.isEmpty {
                        GlassEffectContainer(spacing: 10) {
                            HStack(spacing: 10) {
                                Pill(t("Play"), "play.fill", strong: true) { stage.all(page.songs, shuffled: false) }
                                Round("shuffle", t("Shuffle play"), size: 46) { stage.all(page.songs, shuffled: true) }
                                if let r = page.radio { Round("dot.radiowaves.left.and.right", t("Start artist mix"), size: 46) { stage.artistMix(r) } }
                            }
                        }
                        .padding(.top, 14)
                    }
                } else if o.error == nil { Ghost(150, 12).padding(.top, 8); HStack(spacing: 10) { Ghost(120, 46, radius: 23); Ghost(46, 46, radius: 23); Ghost(46, 46, radius: 23) }.padding(.top, 14) }
            }
            .padding(.horizontal, SIDE)
        }
        .bare()
        if let page {
            if !page.songs.isEmpty {
                VStack(spacing: 8) {
                    ShelfHead(title: page.songsTitle.some ?? "Songs", open: page.allSongsId.map { id in { app.go(.songs(id, artist: page.title), image: page.image, name: tf("{0}: all songs", page.title)) } })
                    SongShelf(songs: page.songs, own: page.title)
                }
                .padding(.top, 24).bare()
            }
            shelves(page)
            if !page.bio.isEmpty { Bio(page: page).bare() }
        } else if o.error != nil { failed } else { VStack { GhostRows(4, number: true); GhostShelf() }.padding(.top, 20).bare() }
    }
}

/// Wiped in a playlist of yours, a song goes out of it.
private struct Wipes: ViewModifier {
    let song: Track, from: String?
    func body(content: Content) -> some View {
        if let from {
            content.swipeActions(edge: .leading, allowsFullSwipe: true) { Button { stage.queue([song], next: true) } label: { Label(t("Play next"), systemImage: "text.line.first.and.arrowtriangle.forward") }.tint(.indigo) }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) { Button(role: .destructive) { app.remove(from: from, song) } label: { Label(t("Remove"), systemImage: "minus.circle") }; Button { stage.queue([song], next: false) } label: { Label(t("Add to queue"), systemImage: "text.line.last.and.arrowtriangle.forward") }.tint(.orange) }
        } else { content.wipes(song) }
    }
}

/// A picture that reaches from side to side and up to the top of the screen, and melts into the page. Pulled down it grows.
private struct Melting<C: View>: View {
    let high: CGFloat?, dark: Bool, glare: CGFloat
    @ViewBuilder let content: C
    @Environment(\.look) private var p
    private var under: Color { p.light ? .white : .black }
    private var much: Double { Double(p.light ? 1 - glare : glare) * 0.6 }
    var body: some View {
        content.frame(maxWidth: .infinity).frame(height: high)
            // The name stands at its lower end: a bright picture gets a little darker there, and in light mode a dark one brighter.
            .overlay { LinearGradient(stops: [.init(color: under.opacity(0), location: 0.45), .init(color: under.opacity(much), location: 0.8), .init(color: under.opacity(much), location: 1)], startPoint: .top, endPoint: .bottom) }
            .overlay(alignment: .top) { LinearGradient(colors: [p.light && !dark ? .white.opacity(0.4) : .black.opacity(0.36), .clear], startPoint: .top, endPoint: .bottom).frame(height: 130) }
            .mask { LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.5), .init(color: .black.opacity(0.62), location: 0.72), .init(color: .black.opacity(0.16), location: 0.92), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
            .visualEffect { c, g in
                let y = g.frame(in: .named("page")).minY, h = max(g.size.height, 1)
                return c.scaleEffect(y > 0 ? 1 + y / h : 1, anchor: .bottom).offset(y: y < 0 ? -y * 0.35 : 0)
            }
    }
}

/// What a page of songs starts with: its cover, its name, and what can be done with all of it.
private struct Head: View {
    let o: Open, title: String, album: Bool, sign: String?, dark: Bool, glare: CGFloat
    @State private var open = false
    @Environment(\.look) private var p

    var body: some View {
        let page = o.page, image = page?.image ?? o.image, all = page?.songs ?? []
        VStack(spacing: 0) {
            if album {
                Cover(url: image, px: 1080, words: false, under: 544).aspectRatio(1, contentMode: .fit).clipShape(.rect(cornerRadius: 24, style: .continuous)).containerRelativeFrame(.horizontal) { w, _ in min(w * 0.7, 330) }
                    .visualEffect { c, g in let y = g.frame(in: .named("page")).minY; return c.scaleEffect(y > 130 ? 1 + (y - 130) / 900 : 1, anchor: .bottom) }.padding(.top, 118).padding(.bottom, 22)
            } else {
                // (Without its name on it: that stands right under it.)
                Melting(high: nil, dark: dark, glare: glare) { if let sign { SignCover(icon: sign).aspectRatio(1, contentMode: .fit) } else { Cover(url: image, px: 1080, words: false, under: 544).aspectRatio(1, contentMode: .fit) } }.padding(.bottom, -64)
            }
            VStack(spacing: 5) {
                Text(title).font(type(title.count > 24 ? 23 : 28, 700, wide: 1.12)).tracking(-0.3).foregroundStyle(p.text).lineLimit(3).accessibilityAddTraits(.isHeader)
                if let page {
                    if !page.subtitle.isEmpty {
                        let line = Text(page.subtitle).font(type(16.5)).foregroundStyle(p.subtle).lineLimit(2)
                        if album { Button { let s = page.songs.first; app.open(s?.artist == page.subtitle ? s!.everyone[0] : Credit(name: page.subtitle.before(",").before(" & ").trimmed, id: nil)) } label: { line }.buttonStyle(.press) } else { line }
                    }
                    let facts = [page.year, all.isEmpty ? "" : app.many(all.count), longOf(all)].filter { !$0.isEmpty }
                    if !facts.isEmpty, page.subtitle != facts[0] { Text(facts.joined(separator: " · ")).font(type(13, 600)).foregroundStyle(p.faint) }
                    if !all.isEmpty { Buttons(o: o).padding(.top, 13) }
                    if !page.about.isBlank { Button { withAnimation(.smooth(duration: 0.3)) { open.toggle() } } label: { Text(page.about).font(type(14)).lineSpacing(3).foregroundStyle(p.subtle).lineLimit(open ? 40 : 2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading) }.buttonStyle(.press(0.99)).padding(.top, 12) }
                } else if o.error == nil { Ghost(120, 14).padding(.top, 3); Ghost(150, 11).padding(.top, 3); HStack(spacing: 14) { Ghost(50, 50, radius: 25); Ghost(168, 50, radius: 25); Ghost(50, 50, radius: 25) }.padding(.top, 13) }
            }
            .multilineTextAlignment(.center).padding(.horizontal, SIDE).padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Shuffle, Play, and whether it's downloaded.
private struct Buttons: View {
    let o: Open
    @Environment(\.look) private var p
    var body: some View {
        let songs = o.songs, now = stage.current?.key, on = stage.playing && songs.contains { $0.key == now }
        let got = loads.state(songs), keep = o.page?.kept
        // First into the library, then onto the phone.
        let add = keep != nil && !app.isKept(keep!.id) && got == .none
        GlassEffectContainer(spacing: 14) {
            HStack(spacing: 14) {
                Round("shuffle", t("Shuffle play"), size: 50) { stage.all(songs, shuffled: true) }
                Pill(t(on ? "Pause" : "Play"), on ? "pause.fill" : "play.fill", strong: true, high: 50, size: 16.5, wide: true) { if on { stage.pause() } else { stage.all(songs, shuffled: false) } }.frame(width: 172)
                if got == .all {
                    Menu { Entries(loads.items(songs, o.page?.title)) } label: { Image(systemName: "checkmark").font(.system(size: 20, weight: .semibold)).foregroundStyle(p.glass ? p.text : p.accent).frame(width: 50, height: 50).plate(.circle, p, touch: true) }.accessibilityLabel(t("Downloaded"))
                } else {
                    Round(add ? "plus" : got == .busy ? "pause.fill" : "arrow.down", t(add ? "Add to Library" : "Download"), size: 50) { if add { withAnimation(.smooth) { app.toggleKept(o) } } else if got == .busy { loads.pause() } else if got == .paused { loads.resume() } else { loads.add(songs, o.page?.title) } }
                        .overlay { if got == .busy || got == .paused { Circle().trim(from: 0, to: max(loads.part(songs), 0.02)).stroke(p.accent, style: StrokeStyle(lineWidth: 2.6, lineCap: .round)).rotationEffect(.degrees(-90)).padding(3).animation(.smooth(duration: 0.3), value: loads.part(songs)).allowsHitTesting(false) } }
                }
            }
        }
    }
}

/// About an artist.
private struct Bio: View {
    let page: Page
    @State private var open = false
    @Environment(\.look) private var p
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(tf("About {0}", page.title))
            HStack(spacing: 22) { ForEach(page.numbers, id: \.self) { f in VStack(alignment: .leading, spacing: 1) { Text(f.number).font(heading(20)).foregroundStyle(p.accent); Text(t(f.what)).font(type(12.5)).foregroundStyle(p.subtle) } } }
            Button { withAnimation(.smooth(duration: 0.3)) { open.toggle() } } label: {
                VStack(alignment: .leading, spacing: 10) { Text(page.bio).font(type(14.5)).lineSpacing(4).foregroundStyle(p.text.opacity(0.86)).lineLimit(open ? nil : 5); if page.bioFromWikipedia { Text(t("From Wikipedia")).font(type(12)).foregroundStyle(p.faint) } }
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).padding(17).slab(24, p)
            }
            .buttonStyle(.press(0.99))
        }
        .padding(.horizontal, SIDE).padding(.top, 34)
    }
}
