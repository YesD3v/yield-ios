// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

// Rows of tiles, and songs.

extension View {
    /// The place a cover flies from, when what it stands for is opened.
    @ViewBuilder func flies(_ id: String, _ space: Namespace.ID?, round: Bool = false, radius: CGFloat = 18) -> some View {
        // (A round one has no corners to tell about: with some, it isn't drawn at all.)
        if let space { if round { matchedTransitionSource(id: id, in: space) } else { matchedTransitionSource(id: id, in: space) { $0.clipShape(.rect(cornerRadius: radius)) } } } else { self }
    }
}

/// Something to open or play: a picture with two lines under it.
struct TileView: View {
    let tile: Tile, key: String
    var wide: CGFloat? = 152
    @Environment(\.look) private var p
    @Environment(\.flight) private var flight

    var body: some View {
        let card = tile.kind == .category, round = tile.isRound, song = tile.kind == .track ? tile.song : nil, ai = app.ai(tile), gray = app.silent(tile)
        Button { app.open(tile, from: key) } label: {
            VStack(alignment: round ? .center : .leading, spacing: 0) {
                TileCover(tile: tile, px: 440).aspectRatio(card ? 1.6 : 1, contentMode: .fit).overlay { if let song, song.key == stage.current?.key { Playing() } }
                    .clipShape(round ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 18, style: .continuous))).gray(gray).flies(key, flight, round: round).overlay(alignment: round ? .top : .topLeading) { if let ai { AiChip(says: ai) } }
                if !card {
                    Text(tile.title).font(type(14.5, 700)).foregroundStyle(p.text).padding(.top, 9).gray(gray)
                    if !tile.subtitle.isEmpty { Text(inWords(tile.subtitle)).font(type(12.5)).foregroundStyle(p.subtle).padding(.top, 1).gray(gray) }
                }
            }
            .lineLimit(1).frame(width: wide)
        }
        .buttonStyle(.press(0.965) { if let song { Yt.warm(song) } }).menu(tile).accessibilityLabel("\(tile.title), \(tile.subtitle)")
    }
}

/// A heading and what's under it; `open`: it leads somewhere.
struct ShelfHead: View {
    let title: String
    var subtitle = ""
    var open: (() -> Void)?
    @Environment(\.look) private var p
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !title.isEmpty {
                if let open { Button(action: open) { HStack(spacing: 5) { Heading(t(title)); Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(p.subtle) } }.buttonStyle(.press(0.98)) } else { Heading(t(title)) }
            }
            if !subtitle.isEmpty { Text(t(subtitle)).font(type(12.8)).foregroundStyle(p.subtle).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, SIDE)
    }
}

/// A row that goes on sideways and stops at whole tiles, or all of them in lines. `more` is asked for when its end is near.
struct ShelfView: View {
    let shelf: Shelf, key: String
    var more: (() -> Void)?

    var body: some View {
        let s = shelf, cards = s.items.allSatisfy { $0.kind == .category }
        VStack(spacing: 12) {
            if !s.title.isEmpty || !s.subtitle.isEmpty {
                ShelfHead(title: s.title, subtitle: s.subtitle, open: s.moreId.map { id in { app.go(id.hasPrefix("VL") || id.hasPrefix("PL") ? .playlist(id) : .browse(id, params: s.moreParams, title: s.title), name: t(s.title)) } })
            }
            if s.wrap {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: cards ? 14 : 20) { ForEach(Array(s.items.enumerated()), id: \.offset) { i, x in TileView(tile: x, key: "\(key)/\(i)", wide: nil) } }.padding(.horizontal, SIDE)
            } else {
                ScrollView(.horizontal) {
                    LazyHGrid(rows: Array(repeating: GridItem(.flexible(), spacing: 14), count: s.double ? 2 : 1), alignment: .top, spacing: 14) {
                        ForEach(Array(s.items.enumerated()), id: \.offset) { i, x in
                            TileView(tile: x, key: "\(key)/\(i)", wide: cards ? 176 : 152).onAppear { if i >= s.items.count - 5, i > 2 { more?() } }
                        }
                    }
                    .scrollTargetLayout().fixedSize(horizontal: false, vertical: true)
                }
                // (Left to itself, a phone lets one swipe go on by one tile only.)
                .contentMargins(.horizontal, SIDE, for: .scrollContent).scrollTargetBehavior(.viewAligned(limitBehavior: .never)).scrollIndicators(.hidden).scrollClipDisabled()
            }
        }
        .padding(.top, 28)
    }
}

// MARK: - songs

/// Whether a song is downloaded, or how far it is on its way.
struct GotMark: View {
    let song: Track
    @Environment(\.look) private var p
    var body: some View {
        let part = loads.active[song.key]
        if part != nil || loads.coming(song.key) {
            ZStack { Circle().stroke(p.text.opacity(0.2), lineWidth: 2); if let part { Circle().trim(from: 0, to: max(part, 0.03)).stroke(p.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.smooth(duration: 0.3), value: part) } }.frame(width: 16, height: 16)
        } else if loads.has(song.key) { Image(systemName: "arrow.down.circle.fill").font(.system(size: 14, weight: .semibold)).symbolRenderingMode(.hierarchical).foregroundStyle(p.subtle).accessibilityLabel(t("Downloaded")) }
    }
}

/// A song in a list: a tap plays it, held it shows its menu, and so do the three dots.
struct SongRow<T: View>: View {
    let song: Track
    var number: Int?
    var playlist: String?
    var note: String?
    var high: CGFloat = 62
    let tap: () -> Void
    @ViewBuilder let tail: T
    @Environment(\.look) private var p

    init(_ s: Track, number: Int? = nil, playlist: String? = nil, note: String? = nil, high: CGFloat = 62, tap: @escaping () -> Void, @ViewBuilder tail: () -> T) { song = s; self.number = number; self.playlist = playlist; self.note = note; self.high = high; self.tap = tap; self.tail = tail() }

    var body: some View {
        let now = stage.current?.key == song.key, away = app.isAway(song), gray = !away && app.silent(song)
        HStack(spacing: 0) {
            Button { if !stage.staysSilent(song) { tap() } } label: {
                HStack(spacing: 0) {
                    // Liked songs have a small heart at the very side.
                    Image(systemName: "heart.fill").font(.system(size: 8)).foregroundStyle(p.accent.opacity(0.85)).opacity(app.isLiked(song) ? 1 : 0).frame(width: SIDE)
                    if let number { Group { if now { PlayingMark(size: 18) } else { Text("\(number)").font(type(15)).monospacedDigit().foregroundStyle(p.subtle) } }.frame(width: 30, alignment: .leading).padding(.trailing, 4).gray(gray) }
                    else { SongCover(song: song).overlay { if now { Playing(size: 20) } }.frame(width: 48, height: 48).clipShape(.rect(cornerRadius: 11, style: .continuous)).padding(.trailing, 13).gray(gray) }
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Group { if now { Moving(song.title, type(15.5, 600), p.accent, on: stage.playing) } else { Text(song.title).font(type(15.5, 600)).foregroundStyle(p.text).lineLimit(1) } }.gray(gray)
                            Marks(song: song, gray: gray)
                        }
                        Text(note ?? song.artist).font(type(13)).foregroundStyle(p.subtle).lineLimit(1).gray(gray)
                    }
                    Spacer(minLength: 8)
                    GotMark(song: song)
                }
                .frame(minHeight: high)
            }
            .buttonStyle(.press(0.985) { Yt.warm(song) })
            tail
        }
        .padding(.trailing, 7).opacity(away ? 0.4 : 1).menu(song, inPlaylist: playlist).accessibilityElement(children: .combine).accessibilityLabel("\(song.title), \(song.artist)")
    }
}
extension SongRow where T == More {
    init(_ s: Track, number: Int? = nil, playlist: String? = nil, note: String? = nil, high: CGFloat = 62, tap: @escaping () -> Void) { self.init(s, number: number, playlist: playlist, note: note, high: high, tap: tap) { More(box: 44) { app.menu(s, inPlaylist: playlist) } } }
}

/// Songs in columns of four that go on sideways, as many as fit with the start of the next one showing.
struct SongShelf: View {
    let songs: [Track]
    /// Whose page it's on: only the others are named then.
    var own: String?
    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(Array(songs.chunks(4).enumerated()), id: \.offset) { c, four in
                    VStack(spacing: 0) { ForEach(Array(four.enumerated()), id: \.offset) { r, s in ShelfRow(song: s, n: c * 4 + r + 1, note: note(s)) { stage.list(songs, c * 4 + r, picked: true) } } }
                        .containerRelativeFrame(.horizontal) { w, _ in w * 0.88 }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByFew)).scrollIndicators(.hidden)
    }
    private func note(_ s: Track) -> String {
        guard let own else { return s.artist }
        let others = s.artist.split { $0 == "," || $0 == "&" }.map { String($0).trimmed }.filter { !$0.isEmpty && $0.lowercased() != own.lowercased() }.prefix(3)
        return [others.isEmpty ? s.album : tf("With {0}", others.joined(separator: ", ")), s.plays].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
private struct ShelfRow: View {
    let song: Track, n: Int, note: String, tap: () -> Void
    @Environment(\.look) private var p
    var body: some View {
        let now = stage.current?.key == song.key, gray = app.silent(song)
        HStack(spacing: 0) {
            Button { if !stage.staysSilent(song) { tap() } } label: {
                HStack(spacing: 0) {
                    Group { if now { PlayingMark(size: 18) } else { Text("\(n)").font(type(14)).monospacedDigit().foregroundStyle(p.subtle) } }.frame(width: 26, alignment: .leading).gray(gray)
                    SongCover(song: song).frame(width: 48, height: 48).clipShape(.rect(cornerRadius: 11, style: .continuous)).gray(gray)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) { Group { if now { Moving(song.title, type(15, 700), p.accent, on: stage.playing) } else { Text(song.title).font(type(15, 700)).foregroundStyle(p.text).lineLimit(1) } }.gray(gray); Marks(song: song, gray: gray) }
                        Text(note).font(type(12.8)).foregroundStyle(p.subtle).lineLimit(1).gray(gray)
                    }
                    .padding(.leading, 12)
                    Spacer(minLength: 6)
                    if app.isLiked(song) { Image(systemName: "heart.fill").font(.system(size: 11)).foregroundStyle(p.accent) }
                }
                .padding(.leading, SIDE).frame(height: 60)
            }
            .buttonStyle(.press(0.98) { Yt.warm(song) })
            More(size: 16) { app.menu(song) }
        }
        .menu(song)
    }
}

/// Play and shuffle, for a list.
struct PlayRow: View {
    let songs: [Track]
    var body: some View {
        GlassEffectContainer(spacing: 10) { HStack(spacing: 10) { Pill(t("Play"), "play.fill", strong: true, wide: true) { stage.all(songs, shuffled: false) }; Pill(t("Shuffle"), "shuffle", wide: true) { stage.all(songs, shuffled: true) } } }.padding(.horizontal, SIDE).padding(.vertical, 8)
    }
}

/// Lists without the phone's own look: just the rows.
extension View {
    func bare() -> some View { listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.clear) }
    func plainList() -> some View { listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 0).listRowSpacing(0) }
    /// Wiped to the right a song plays next, to the left it goes to the end of the queue, or is liked.
    func wipes(_ s: Track) -> some View {
        swipeActions(edge: .leading, allowsFullSwipe: true) { Button { stage.queue([s], next: true) } label: { Label(t("Play next"), systemImage: "text.line.first.and.arrowtriangle.forward") }.tint(.indigo) }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) { Button { stage.queue([s], next: false) } label: { Label(t("Add to queue"), systemImage: "text.line.last.and.arrowtriangle.forward") }.tint(.orange); Button { app.toggleLike(s) } label: { Label(t("Liked Songs"), systemImage: app.isLiked(s) ? "heart.slash.fill" : "heart.fill") }.tint(.pink) }
    }
}
