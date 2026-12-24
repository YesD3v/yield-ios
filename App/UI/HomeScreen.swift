// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

/// Home: one button for everything that's yours, the sound itself flowing out of it, and under it what was picked for you.
struct HomeScreen: View {
    @State private var at = ScrollPosition(edge: .top)
    @Environment(\.look) private var p

    var body: some View {
        let hidden = app.set.taste.hiddenRows
        let rows: [Shelf] = { var r = app.home.shelves.filter { !hidden.contains($0.title) }; if let n = news.row, !hidden.contains(n.title) { r.insert(n, at: min(1, r.count)) }; return r }()
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HomeTop()
                if rows.isEmpty {
                    if app.homeBusy || !app.ready { GhostShelf(); GhostShelf() }
                    else if app.cutOff { Nothing("wifi.slash", t(app.set.offlineMode ? "Offline mode" : "No internet"), t("Your mixes come back by themselves once you're connected. What's on this phone is in your Library."), button: t("Open Library")) { app.pick(.library) } }
                    else { Text(t("Play or like a few songs (or import a playlist) and Home fills up with mixes and songs picked for you.")).font(type(15)).lineSpacing(4).foregroundStyle(p.subtle).padding(.horizontal, SIDE).padding(.vertical, 26) }
                }
                ForEach(Array(rows.enumerated()), id: \.element.title) { i, s in ShelfView(shelf: s, key: "home/\(s.title)").transition(.opacity) }
            }
            .animation(.smooth(duration: 0.35), value: rows.count).padding(.bottom, 24)
        }
        .scrollPosition($at).upAgain(.home, $at).onBackdrop().navigationTitle(t("Home")).toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { if app.cutOff { app.tell(t("No internet")) } else { app.buildHome(UInt64.random(in: 0 ... .max)) } } label: { Image(systemName: "arrow.clockwise").symbolEffect(.rotate, isActive: app.homeBusy) }.accessibilityLabel(t("Get new picks"))
                Button { app.go(.setting("")) } label: { Image(systemName: "gearshape.fill") }.accessibilityLabel(t("Settings"))
            }
        }
        .refreshable { if !app.cutOff { app.buildHome(UInt64.random(in: 0 ... .max)); while app.homeBusy { try? await Task.sleep(for: .milliseconds(200)) } } }
    }
}

private struct HomeTop: View {
    @Environment(\.look) private var p
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            (Text("\(t("My")) ").foregroundStyle(p.text) + Text(t("Mix")).foregroundStyle(p.accent)).font(type(58, 700, wide: 1.26)).tracking(-0.6).lineLimit(1).minimumScaleFactor(0.5).accessibilityAddTraits(.isHeader)
            HStack(spacing: 3) {
                Button {
                    let all = app.home.myMix
                    if all.isEmpty { app.tell(t("Play or like a few songs first, and your mixes appear here")) } else { deck.all(all, shuffled: true) }
                } label: {
                    Image(systemName: "play.fill").font(.system(size: 28, weight: .bold)).foregroundStyle(p.onAccent).offset(x: 2).frame(width: 68, height: 68).plate(.circle, p, tint: p.accent, touch: true)
                        .background { Beating { pulse in Circle().fill(p.accent.opacity(0.18)).scaleEffect(1 + 0.27 * CGFloat(pulse.beat)) } }
                }
                .buttonStyle(.press(0.94)).accessibilityLabel(t("Play all your mixes, shuffled"))
                Flow().frame(height: 92).frame(maxWidth: .infinity)
            }
        }
        .padding(.leading, SIDE)
    }
}

// MARK: - Explore

/// An album that fits you in the spotlight, what's hot, and rows that go on sideways.
struct ExploreScreen: View {
    @State private var at = ScrollPosition(edge: .top)
    var body: some View {
        let e = app.explore
        ScrollView {
            LazyVStack(spacing: 0) {
                if app.cutOff, e.rows.isEmpty { Nothing("wifi.slash", t(app.set.offlineMode ? "Offline mode" : "No internet"), t("Explore comes back by itself once you're connected.")).padding(.top, 120) }
                else {
                    if !e.spots.isEmpty { Spotlight(spots: e.spots).transition(.opacity) } else if app.exploreBusy { GhostSpot() }
                    if app.exploreFailed, e.rows.isEmpty { Nothing("globe", t("Explore couldn't be loaded right now."), button: t("Try again")) { app.loadExplore() } } else { WhatsHot() }
                    if e.rows.isEmpty, app.exploreBusy { GhostShelf() }
                    ForEach(Array(e.rows.enumerated()), id: \.element.title) { i, s in ShelfView(shelf: s, key: "explore/\(s.title)") { app.moreTiles(app.exploreAsked, s) { app.putRow(i, $0) } }.transition(.opacity) }
                }
            }
            .animation(.smooth(duration: 0.35), value: e.rows.count).padding(.bottom, 24)
        }
        .scrollPosition($at).upAgain(.explore, $at).onBackdrop().toolbarVisibility(.hidden, for: .navigationBar).onAppear { app.loadExplore() }
    }
}

/// With the others looking out behind it. Swiped, the next one comes forward.
private struct Spotlight: View {
    let spots: [Spot]
    @State private var at = 0
    @State private var drag: CGFloat = 0
    @Environment(\.look) private var p
    @Environment(\.flight) private var flight

    var body: some View {
        let n = spots.count, now = ((at % n) + n) % n, a = spots[now]
        VStack(spacing: 0) {
            GeometryReader { g in
                let side = min(g.size.width * 0.62, 290), left = (g.size.width - side * 1.36) / 2
                ZStack(alignment: .topLeading) { ForEach(spots.indices, id: \.self) { i in record(i, now, side, left) } }
            }
            .aspectRatio(1 / 0.68, contentMode: .fit)
            // Which one it is: the lit dot is long.
            HStack(spacing: 6) { ForEach(spots.indices, id: \.self) { i in Capsule().fill(p.accent.opacity(i == now ? 1 : 0.28)).frame(width: i == now ? 20 : 6, height: 6) } }.padding(.top, 16).accessibilityHidden(true)
            words(a, now).id(now).transition(.asymmetric(insertion: .offset(x: 40).combined(with: .opacity), removal: .opacity)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, SIDE).padding(.top, 14)
        }
        .contentShape(.rect)
        .simultaneousGesture(DragGesture(minimumDistance: 14).onChanged { if abs($0.translation.width) > abs($0.translation.height) { drag = $0.translation.width } }.onEnded { g in
            withAnimation(.spring(duration: 0.55, bounce: 0.18)) { if abs(g.translation.width) > 54, abs(g.translation.width) > abs(g.translation.height) { at += g.translation.width < 0 ? 1 : -1 }; drag = 0 }
        })
        .sensoryFeedback(.selection, trigger: at)
    }

    /// One of the covers: the one in front, or one that looks out behind it.
    private func record(_ i: Int, _ now: Int, _ side: CGFloat, _ left: CGFloat) -> some View {
        let n = spots.count, depth = (i + n - now) % n, tile = spots[i].tile
        let k: CGFloat = depth == 0 ? 1 : depth == 1 ? 0.83 : depth == 2 ? 0.68 : 0.56, beyond: CGFloat = depth == 0 ? 0 : depth == 1 ? 0.19 : depth == 2 ? 0.36 : 0.38
        let shade: Double = depth == 0 ? 0 : depth == 1 ? 0.38 : depth == 2 ? 0.62 : 0.8, pulled: CGFloat = depth == 0 ? drag * 0.35 : 0
        let x: CGFloat = left + side * (1 + beyond) - side * (1 + k) / 2 + pulled
        return Button { if depth == 0 { app.open(tile, from: "spot/\(i)") } else { withAnimation(.spring(duration: 0.55, bounce: 0.18)) { at += depth } } } label: {
            Cover(url: tile.image, px: 800).overlay { Color.black.opacity(shade) }.frame(width: side, height: side).clipShape(.rect(cornerRadius: 24, style: .continuous)).flies("spot/\(i)", flight, radius: 24)
        }
        .buttonStyle(.press(0.97)).menu(tile).scaleEffect(k).shadow(color: .black.opacity(0.35), radius: 18, y: 10).offset(x: x, y: 8).opacity(depth <= 2 ? 1 : 0).zIndex(Double(n - depth)).accessibilityHidden(depth > 0)
    }

    /// What it is, who it's by, and what can be done with it.
    private func words(_ a: Spot, _ now: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) { ForEach([a.kind, a.out, a.style].filter { !$0.isEmpty }, id: \.self) { Tag(text: $0) } }
            Button { app.open(a.tile, from: "spot/\(now)") } label: {
                Text(a.tile.title).font(type(size(a.tile.title.count), 700, wide: 1.16)).tracking(-0.4).foregroundStyle(p.accent).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
            }
            .buttonStyle(.press(0.98)).padding(.top, 10)
            Button { app.open(Credit(name: a.tile.by.before(",").trimmed, id: nil)) } label: { Text(a.tile.by).font(type(17, 600)).foregroundStyle(p.subtle).lineLimit(1) }.buttonStyle(.press).padding(.top, 4)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Pill(t("Play"), "play.fill", strong: true) { app.play(a.tile) }
                    Menu { Entries(app.menu(a.tile)) } label: { Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold)).foregroundStyle(p.text).frame(width: 46, height: 46).plate(.circle, p, touch: true) }.accessibilityLabel(t("More"))
                }
            }
            .padding(.top, 14)
        }
    }
    private func size(_ n: Int) -> CGFloat { n <= 8 ? 50 : n <= 13 ? 42 : n <= 20 ? 35 : n <= 32 ? 29 : n <= 50 ? 25 : 21 }
}

/// A small plate with a word on it.
struct Tag: View {
    let text: String
    @Environment(\.look) private var p
    var body: some View { Text(text).font(type(12.5, 600)).foregroundStyle(p.text).lineLimit(1).padding(.horizontal, 11).frame(height: 27).background(p.chip, in: .capsule) }
}

private struct GhostSpot: View {
    var body: some View { VStack(alignment: .leading, spacing: 14) { Ghost(250, 250, radius: 24).frame(maxWidth: .infinity).padding(.top, 16).padding(.bottom, 30); Ghost(210, 26); Ghost(260, 44); Ghost(130, 18); Ghost(120, 46, radius: 23) }.padding(.horizontal, SIDE) }
}

/// What's hot: one list at a time, the types of music you play most first.
private struct WhatsHot: View {
    @Environment(\.look) private var p
    var body: some View {
        let songs = app.hot
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ShelfHead(title: "What's hot") { app.openHot() }
                GlassEffectContainer(spacing: 8) { HStack(spacing: 8) { Round("play.fill", t("Play them all"), size: 40) { deck.all(app.hot, shuffled: false) }; Round("shuffle", t("Shuffle play"), size: 40) { deck.all(app.hot, shuffled: true) } } }.padding(.trailing, 16).opacity(songs.isEmpty ? 0 : 1).animation(.smooth, value: songs.isEmpty)
            }
            Chips { ForEach(app.explore.lists) { l in Chip(t(l.name), on: app.hotId == l.id) { withAnimation(.smooth(duration: 0.3)) { app.loadHot(l.id) } } } }
            // One list goes over into the next.
            ZStack(alignment: .topLeading) {
                if app.hotBusy { GhostRows(4).transition(.opacity) } else if songs.isEmpty { Text(t("This list couldn't be loaded right now.")).font(type(14.5)).foregroundStyle(p.subtle).padding(SIDE) } else { SongShelf(songs: songs).id(app.hotId).transition(.opacity) }
            }
            .frame(height: 240, alignment: .top).animation(.smooth(duration: 0.3), value: app.hotBusy)
        }
        .padding(.top, 32)
    }
}
