// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI
import UniformTypeIdentifiers

/// The Library's sections: their key, their sign, their name.
let SECTS = [("playlists", "music.note.list", "Playlists"), ("artists", "music.microphone", "Artists"), ("albums", "square.stack", "Albums"), ("songs", "music.note", "Songs"), ("downloads", "arrow.down.circle", "Downloads"), ("local", "folder", "Your own music")]
private let ORDERS = [("added", "Newest first"), ("az", "A to Z"), ("own", "Your order")]
private let TWO = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

/// The Library: what's pinned on top, its sections, and what came in last.
struct LibraryScreen: View {
    @State private var at = ScrollPosition(edge: .top)
    @State private var pinning = false
    @Environment(\.look) private var p

    var body: some View {
        let pins = app.pinnedItems(), recent = app.libraryRecent, set = app.set
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !pins.isEmpty { Pins(pins: pins, editing: $pinning) }
                VStack(spacing: 0) {
                    ForEach(set.libraryAll.filter(set.librarySections.contains), id: \.self) { k in
                        if let s = SECTS.first(where: { $0.0 == k }) { GoRow(icon: s.1, text: t(s.2), last: k == set.libraryAll.last(where: set.librarySections.contains)) { app.go(k == "local" ? .local : .shelf(k, here: false), name: t(s.2)) } }
                    }
                }
                .slab(26, p).padding(.horizontal, 16).padding(.top, 10)
                if !recent.isEmpty {
                    Heading(t("Recently added")).padding(.horizontal, SIDE).padding(.top, 30).padding(.bottom, 14)
                    LazyVGrid(columns: TWO, spacing: 20) { ForEach(recent) { LibTile(item: $0, key: "recent/\($0.key)") } }.padding(.horizontal, SIDE)
                } else if app.ready, app.cutOff { Nothing("wifi.slash", t(set.offlineMode ? "Offline mode" : "No internet"), t("Your playlists and albums come back by themselves once you're connected. What you've downloaded stays here.")) }
                else if app.ready { Nothing("square.stack", t("Your Library is empty"), t("Playlists you make, albums you add and lists you bring in from other apps show up here."), button: t("Import a playlist")) { app.go(.setting("import")) } }
            }
            .padding(.bottom, 24).animation(.smooth(duration: 0.35), value: recent.count).animation(.smooth(duration: 0.35), value: pins.count)
        }
        .scrollPosition($at).upAgain(.library, $at).onBackdrop().navigationTitle(t("Library")).toolbarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if pinning { Button(t("Done"), systemImage: "checkmark") { withAnimation { pinning = false } } } else {
                    Button { app.edit(nil) } label: { Image(systemName: "plus") }.accessibilityLabel(t("New playlist"))
                    Menu {
                        if !pins.isEmpty { Button { withAnimation { pinning = true } } label: { Label(t("Edit pins"), systemImage: "pin") } }
                        Button { app.sheet = .sections } label: { Label(t("Edit sections"), systemImage: "list.bullet") }
                        Divider()
                        Picker(selection: Binding(get: { app.set.libraryOrder }, set: { k in app.change { $0.libraryOrder = k } })) { ForEach(ORDERS, id: \.0) { Text(t($0.1)).tag($0.0) } } label: { Label(t("Sort by"), systemImage: "arrow.up.arrow.down") }.pickerStyle(.menu)
                        Button { app.go(.setting("import")) } label: { Label(t("Import"), systemImage: "link") }
                    } label: { Image(systemName: "ellipsis") }.accessibilityLabel(t("More"))
                }
            }
        }
    }
}

/// A row that leads somewhere.
struct GoRow: View {
    let icon: String, text: String
    var about = "", last = false
    let act: () -> Void
    @Environment(\.look) private var p
    var body: some View {
        Button(action: act) {
            HStack(spacing: 0) {
                Image(systemName: icon).font(.system(size: 20, weight: .medium)).foregroundStyle(p.accent).frame(width: 30).padding(.trailing, 12)
                Text(text).font(type(17, 600)).foregroundStyle(p.text).frame(maxWidth: .infinity, alignment: .leading)
                if !about.isEmpty { Text(about).font(type(14)).foregroundStyle(p.subtle).padding(.trailing, 8) }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.faint)
            }
            .padding(.horizontal, 17).frame(height: 54).overlay(alignment: .bottom) { if !last { Rectangle().fill(p.divider).frame(height: 0.7).padding(.leading, 59).padding(.trailing, 16) } }
        }
        .buttonStyle(.press(0.985))
    }
}

/// Something in the library, as a tile.
struct LibTile: View {
    let item: LibItem, key: String
    var small = false
    var tap: (() -> Void)?
    @Environment(\.look) private var p
    @Environment(\.flight) private var flight

    var body: some View {
        let i = item, round = i.group == 3, middle = small || round, ai = app.ai(i), gray = app.silent(i)
        Button { if let tap { tap() } else if let s = i.song { stage.list([s], 0, picked: true) } else if let to = i.place { app.go(to, image: round ? app.face(i.title) : i.image, name: i.title, from: key) } } label: {
            VStack(alignment: middle ? .center : .leading, spacing: 0) {
                LibCover(item: i, px: small ? 360 : 540).aspectRatio(1, contentMode: .fit).overlay { if let s = i.song, s.key == stage.current?.key { Playing() } }.clipShape(round ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 18, style: .continuous))).gray(gray).flies(key, flight, round: round).overlay(alignment: round ? .top : .topLeading) { if let ai, i.song == nil { AiChip(says: ai) } }
                HStack(spacing: 5) { Text(i.title).font(type(small ? 13 : 14.5, 700)).foregroundStyle(p.text).gray(gray); if let s = i.song { Marks(song: s, gray: gray) } }.padding(.top, 8)
                if !small { Text(i.subtitle).font(type(12.5)).foregroundStyle(p.subtle).padding(.top, 1).gray(gray) }
            }
            .lineLimit(1)
        }
        .buttonStyle(.press(0.965)).menu(i)
    }
}

/// What's pinned: in the middle of the page, three to a row.
private struct Pins: View {
    let pins: [LibItem]
    @Binding var editing: Bool
    @State private var turn = false
    @Environment(\.look) private var p
    var body: some View {
        VStack(spacing: 16) {
            ForEach(Array(pins.chunks(3).enumerated()), id: \.offset) { r, row in
                HStack(spacing: 16) {
                    ForEach(Array(row.enumerated()), id: \.element.key) { c, i in
                        LibTile(item: i, key: "pin/\(i.key)", small: true, tap: editing ? {} : nil).frame(width: pins.count == 1 ? 132 : 108)
                            .overlay(alignment: .topLeading) { if editing { Round("minus", t("Unpin"), size: 28, strong: true) { withAnimation(.spring) { app.togglePin(i.key); if app.set.pinned.isEmpty { editing = false } } }.offset(x: -9, y: -9).transition(.scale.combined(with: .opacity)) } }
                            // They shake a little while they're being edited.
                            .rotationEffect(.degrees(editing ? turn ? 1.3 : -1.3 : 0)).animation(editing ? .easeInOut(duration: 0.13 + Double((r * 3 + c) % 3) * 0.017).repeatForever() : .smooth, value: turn)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity).padding(.top, 8).padding(.bottom, 12).onChange(of: editing) { turn = $1 }
    }
}

// MARK: - one of its sections

struct ShelfPage: View {
    let what: String, here: Bool
    @State private var picking = false
    @Environment(\.look) private var p
    @Environment(\.flight) private var flight

    /// All of it plays without the internet.
    private func isHere(_ i: LibItem) -> Bool { let s = app.songs(of: i.place) ?? []; return !s.isEmpty && s.allSatisfy { Offline.has($0.key) } }

    var body: some View {
        let _ = loads.version, name = t(SECTS.first { $0.0 == what }?.2 ?? "")
        Group {
            switch what {
            case "downloads": downloads
            case "songs":
                let songs = app.sortedSongs
                List {
                    PlayRow(songs: songs).bare()
                    ForEach(Array(songs.enumerated()), id: \.element.key) { i, s in SongRow(s) { stage.tapped(songs, i) }.bare().wipes(s) }
                }
                .plainList()
            case "artists":
                let names = here ? Set(Offline.songs().compactMap { $0.everyone.first.map { "artist:\(squash($0.name))" } }) : [], all = here ? app.libraryArtists.filter { names.contains($0.key) } : app.libraryArtists
                List { ForEach(all) { artist($0).bare() } }.plainList()
            default:
                let every = what == "albums" ? app.libraryAlbums : app.libraryPlaylists, all = here ? every.filter(isHere) : every
                ScrollView {
                    if all.isEmpty { Nothing("music.note.list", t("Nothing here yet")) }
                    LazyVGrid(columns: TWO, spacing: 20) { ForEach(all) { LibTile(item: $0, key: "\(what)/\($0.key)") } }.padding(.horizontal, SIDE).padding(.top, 8).padding(.bottom, 24)
                }
            }
        }
        .onBackdrop().navigationTitle(name).toolbarTitleDisplayMode(.large)
        .toolbar {
            if what == "playlists", !here { ToolbarItem(placement: .topBarTrailing) { Button { app.edit(nil) } label: { Image(systemName: "plus") }.accessibilityLabel(t("New playlist")) } }
            if what == "downloads" {
                ToolbarItem(placement: .topBarTrailing) { let on = loads.on && !loads.paused; Button { if on { loads.pause() } else { app.go(.setting("storage")) } } label: { Image(systemName: on ? "pause.fill" : "internaldrive") }.accessibilityLabel(t(on ? "Pause download" : "Storage")) }
            }
        }
    }

    private func artist(_ i: LibItem) -> some View {
        Button { if let to = i.place { app.go(to, image: app.face(i.title), name: i.title, from: "artists/\(i.key)") } } label: {
            HStack(spacing: 14) {
                LibCover(item: i, px: 160).frame(width: 54, height: 54).clipShape(.circle).gray(app.silent(i)).flies("artists/\(i.key)", flight, round: true)
                VStack(alignment: .leading, spacing: 1) { Text(i.title).font(type(16, 600)).foregroundStyle(p.text); Text(i.subtitle).font(type(13)).foregroundStyle(p.subtle) }.lineLimit(1).gray(app.silent(i))
                Spacer()
                if let ai = app.ai(i) { AiMark(says: ai) }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.faint)
            }
            .padding(.horizontal, SIDE).frame(height: 70)
        }
        .buttonStyle(.press(0.985)).menu(i)
    }

    private var downloads: some View {
        let recent = (app.libraryPlaylists + app.libraryAlbums).filter(isHere), songs = Offline.songs()
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 0) { ForEach(SECTS.prefix(4), id: \.0) { s in GoRow(icon: s.1, text: t(s.2), last: s.0 == "songs") { app.go(s.0 == "songs" ? .downloads : .shelf(s.0, here: true), name: t(s.2)) } } }.slab(26, p).padding(.horizontal, 16).padding(.top, 8)
                if !recent.isEmpty || !songs.isEmpty { Heading(t("Recently downloaded")).padding(.horizontal, SIDE).padding(.top, 28).padding(.bottom, 12) }
                if !recent.isEmpty { LazyVGrid(columns: TWO, spacing: 20) { ForEach(recent) { LibTile(item: $0, key: "down/\($0.key)") } }.padding(.horizontal, SIDE) }
                else if !songs.isEmpty { ForEach(Array(songs.prefix(30).enumerated()), id: \.element.key) { i, s in SongRow(s) { stage.tapped(songs, i) } } }
                else { Nothing("arrow.down.circle", t("Nothing downloaded yet"), t("Songs, albums and playlists you download play without the internet.")) }
            }
            .padding(.bottom, 24)
        }
    }
}
extension Yield { var sortedSongs: [Track] { everySong.map { ($0.title.lowercased(), $0) }.sorted { $0.0 < $1.0 }.map(\.1) } }

// MARK: - search

/// Moods and genres to look through, and once the field is tapped, everything there is.
struct SearchScreen: View {
    @State private var on = false
    @State private var at = ScrollPosition(edge: .top)
    @Environment(\.look) private var p

    var body: some View {
        let cards = app.explore.rows.first { $0.items.allSatisfy { $0.kind == .category } }?.items ?? []
        ZStack {
            if on || !app.query.isEmpty { Results(close: { on = false }).transition(.opacity) } else {
                ScrollView {
                    if cards.isEmpty {
                        if app.cutOff { Nothing("wifi.slash", t("No internet"), t("Your Library can still be searched.")) } else { LazyVGrid(columns: TWO, spacing: 14) { ForEach(0..<10) { _ in Ghost(nil, 108, radius: 18) } }.padding(.horizontal, SIDE) }
                    }
                    LazyVGrid(columns: TWO, spacing: 14) { ForEach(Array(cards.enumerated()), id: \.offset) { i, x in TileView(tile: x, key: "genre/\(i)", wide: nil) } }.padding(.horizontal, SIDE).padding(.top, 8).padding(.bottom, 24)
                }
                .scrollPosition($at).transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.25), value: on).onBackdrop().navigationTitle(t("Search")).toolbarTitleDisplayMode(.large).upAgain(.search, $at)
        .searchable(text: Binding(get: { app.query }, set: { app.search($0) }), isPresented: $on, prompt: Text(t("Artists, songs, lyrics and more")))
        .searchScopes(Binding(get: { app.searchMine }, set: { app.searchMine = $0 })) { Text("Yield").tag(false); Text(t("Library")).tag(true) }
        .onSubmit(of: .search) { if Links.parse(app.query) != nil { let q = app.query; app.search(""); on = false; app.bringIn(q) } }
        .onAppear { app.loadExplore() }
    }
}

private struct Results: View {
    let close: () -> Void
    @Environment(\.look) private var p
    private static let KINDS = [("All", "square.grid.2x2"), ("Songs", "music.note"), ("Artists", "music.microphone"), ("Albums", "square.stack"), ("Playlists", "music.note.list")]

    private func picked(_ s: Track) { app.remember(Tile.of(s, [s], 0)) }

    var body: some View {
        let q = app.query, link = Links.parse(q), kind = app.searchKind
        List {
            if let link { opens(link, q).bare() }
            else if q.isBlank {
                let recent = app.set.recentTiles
                if recent.isEmpty {
                    Nothing("magnifyingglass", t("Search everything on Yield"), t("Or paste a link to a playlist, an album or a song from another app.")).bare()
                    Paste { close(); app.search("") }.frame(maxWidth: .infinity).padding(.top, -28).bare()
                } else {
                    HStack { Text(t("Recent searches")).font(heading(19)).foregroundStyle(p.text); Spacer(); Button(t("Clear")) { withAnimation { app.change { $0.recentTiles = []; $0.recentSearches = [] } } }.font(type(14.5, 600)).foregroundStyle(p.accent).buttonStyle(.press) }.padding(.horizontal, SIDE).padding(.vertical, 8).bare()
                    ForEach(recent, id: \.key) { x in Found(x: x, key: "recents/\(x.key)").bare() }.onDelete { i in app.change { $0.recentTiles.remove(atOffsets: i) } }
                }
            } else if app.searchMine { mine(q) } else {
                Chips { ForEach(Array(Results.KINDS.enumerated()), id: \.offset) { i, k in Chip(t(k.0), k.1, on: kind == i) { withAnimation(.smooth(duration: 0.25)) { app.searchKind = i } } } }.bare()
                found(q, kind)
            }
        }
        .plainList().scrollDismissesKeyboard(.immediately)
    }

    private func opens(_ link: WebLink, _ q: String) -> some View {
        Button { app.search(""); close(); app.bringIn(q) } label: {
            HStack(spacing: 13) {
                Emblem.of(link.service).fill(Color(RGB(0xFF000000 | link.service.color))).frame(width: 30, height: 30).frame(width: 54, height: 54).plate(.rect(cornerRadius: 15, style: .continuous), p)
                VStack(alignment: .leading, spacing: 2) { Text(t("Open this link")).font(type(16, 700)).foregroundStyle(p.text); Text(t(link.describe)).font(type(13)).foregroundStyle(p.subtle).lineLimit(3) }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.faint)
            }
            .padding(.horizontal, SIDE).padding(.vertical, 10)
        }
        .buttonStyle(.press(0.985))
    }

    @ViewBuilder private func mine(_ q: String) -> some View {
        let songs = app.mine(q), w = q.trimmed.lowercased(), shelves = Array((app.libraryArtists + app.libraryPlaylists + app.libraryAlbums).filter { $0.title.lowercased().contains(w) }.prefix(12))
        ForEach(shelves) { i in Shelfed(item: i).bare() }
        ForEach(Array(songs.enumerated()), id: \.element.key) { i, s in SongRow(s) { picked(s); stage.list(songs, i) }.bare().wipes(s) }
        if songs.isEmpty, shelves.isEmpty { Nothing("square.stack", t("Nothing in your Library")).bare() }
    }

    @ViewBuilder private func found(_ q: String, _ kind: Int) -> some View {
        let songs = app.shownSongs, tiles = app.shownTiles, here = kind == 0 ? Array(app.mine(q).prefix(3)) : [], own = Set(here.map { squash($0.title + $0.primaryArtist) })
        // The artist first, when that's plainly who is meant.
        let sure = kind == 0 ? tiles.first { $0.isRound && squash($0.title) == squash(q) } : nil
        if songs.isEmpty, tiles.isEmpty, app.searchBusy { GhostRows(8).bare() }
        ForEach(Array(here.enumerated()), id: \.element.key) { i, s in SongRow(s, note: "\(t("From your library")) · \(s.artist)") { picked(s); stage.list(here, i) }.bare().wipes(s) }
        if let sure { Found(x: sure, key: "found/sure").bare() }
        if kind <= 1 {
            ForEach(Array(songs.filter { kind == 1 || !own.contains(squash($0.title + $0.primaryArtist)) }.prefix(kind == 0 ? 12 : 40).enumerated()), id: \.offset) { _, s in SongRow(s, note: kind == 0 ? "\(t("Song")) · \(s.artist)" : nil) { picked(s); stage.list([s], 0, picked: true) }.bare().wipes(s) }
        }
        if kind != 1 {
            ForEach(Array(tiles.filter { $0 != sure && Results.of($0, kind) }.enumerated()), id: \.offset) { i, x in Found(x: x, key: "found/\(i)").bare() }
        }
        if songs.isEmpty, tiles.isEmpty, !app.searchBusy { none.bare() }
        else if let limited = app.searchLimited, !app.searchBusy {
            HStack(spacing: 10) {
                Text(t(limited ? "Some results are missing: rate limited by YouTube" : "Some results are missing: YouTube Music didn't answer")).font(type(13.5)).foregroundStyle(p.subtle)
                Button(t("Try again"), action: again).font(type(13.5, 700)).foregroundStyle(p.accent).buttonStyle(.press)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, SIDE).padding(.vertical, 14).bare()
        }
        // What's made with AI isn't shown, but it's said that it's there.
        let hidden = (kind <= 1 ? app.foundSongs.count - songs.count : 0) + (kind != 1 ? app.foundTiles.filter { Results.of($0, kind) }.count - tiles.filter { Results.of($0, kind) }.count : 0)
        if hidden > 0 {
            HStack(spacing: 10) {
                Text(hidden == 1 ? t("1 result made with AI is hidden") : tf("{0} results made with AI are hidden", hidden)).font(type(13.5)).foregroundStyle(p.subtle)
                Button(t("Show")) { withAnimation(.smooth(duration: 0.25)) { app.searchAi = true } }.font(type(13.5, 700)).foregroundStyle(p.accent).buttonStyle(.press)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, SIDE).padding(.vertical, 14).bare()
        }
    }
    private func again() { app.search(app.query, now: true) }
    /// Nothing found, and why.
    @ViewBuilder private var none: some View {
        if app.cutOff { Nothing("wifi.slash", t("No internet")) }
        else if app.searchLimited == true { Nothing("clock", t("Rate limited by YouTube"), t("That's about your connection, not about what you searched for: YouTube turns it away for a while after many questions. Try again in a few minutes, or without a VPN."), button: t("Try again"), act: again) }
        else if app.searchLimited == false { Nothing("questionmark.circle", t("YouTube Music didn't answer"), t("Check your internet connection, then try again."), button: t("Try again"), act: again) }
        else { Nothing("magnifyingglass", t("Nothing found"), t("YouTube Music has nothing like that. Check the spelling, or try fewer words.")) }
    }
    /// Whether it belongs under All, Artists, Albums or Playlists.
    private static func of(_ i: Tile, _ kind: Int) -> Bool { kind == 0 || kind == 2 && i.isRound || kind == 3 && i.kind == .album || kind == 4 && i.kind == .playlist }
}

/// Takes a link that was copied in another app. (The phone's own button for it: it doesn't ask first whether that's all right.)
struct Paste: View {
    /// It was one that Yield can open.
    var taken: () -> Void = {}
    @Environment(\.look) private var p
    var body: some View {
        PasteButton(payloadType: String.self) { s in DispatchQueue.main.async { if let link = s.first?.trimmed { if Links.parse(link) != nil { taken() }; app.bringIn(link) } } }.buttonBorderShape(.capsule).tint(p.accent)
    }
}

/// Something that was found, or looked for before: a song plays, the rest opens.
private struct Found: View {
    let x: Tile, key: String
    @Environment(\.look) private var p
    @Environment(\.flight) private var flight
    var body: some View {
        let kind = t(x.kind == .track ? "Song" : [.album, .spotAlbum, .named].contains(x.kind) ? "Album" : x.isRound ? "Artist" : "Playlist")
        let line = x.subtitle.isEmpty ? kind : [kind, "Album", "Single", "EP"].contains { x.subtitle.hasPrefix($0) } ? x.subtitle : "\(kind) · \(inWords(x.subtitle))"
        if x.kind == .track, let s = x.song { SongRow(s, note: "\(kind) · \(s.artist)") { app.remember(x); stage.list([s], 0, picked: true) } } else {
            let ai = app.ai(x), gray = app.silent(x)
            HStack(spacing: 0) {
                Button { app.remember(x); app.open(x, from: key) } label: {
                    HStack(spacing: 13) {
                        Cover(url: x.image, px: 160, words: false).frame(width: 48, height: 48).clipShape(x.isRound ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 11, style: .continuous))).gray(gray).flies(key, flight, round: x.isRound, radius: 11)
                        VStack(alignment: .leading, spacing: 1) { Text(x.title).font(type(15.5, 600)).foregroundStyle(p.text); Text(line).font(type(13)).foregroundStyle(p.subtle) }.lineLimit(1).gray(gray)
                        Spacer(minLength: 0)
                        if let ai { AiMark(says: ai) }
                    }
                    .padding(.leading, SIDE).frame(minHeight: 62)
                }
                .buttonStyle(.press(0.985))
                More(box: 44) { app.menu(x) }.padding(.trailing, 7)
            }
            .menu(x)
        }
    }
}
private struct Shelfed: View {
    let item: LibItem
    @Environment(\.look) private var p
    @Environment(\.flight) private var flight
    var body: some View {
        let i = item, key = "mine/\(i.key)", round = i.group == 3, ai = app.ai(i), gray = app.silent(i)
        Button { if let to = i.place { app.go(to, image: round ? app.face(i.title) : i.image, name: i.title, from: key) } } label: {
            HStack(spacing: 13) {
                LibCover(item: i, px: 160).frame(width: 48, height: 48).clipShape(round ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 11, style: .continuous))).gray(gray).flies(key, flight, round: round, radius: 11)
                VStack(alignment: .leading, spacing: 1) { Text(i.title).font(type(15.5, 600)).foregroundStyle(p.text); Text(i.subtitle).font(type(13)).foregroundStyle(p.subtle) }.lineLimit(1).gray(gray)
                Spacer()
                if let ai { AiMark(says: ai) }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.faint)
            }
            .padding(.horizontal, SIDE).frame(height: 64)
        }
        .buttonStyle(.press(0.985)).menu(i)
    }
}
