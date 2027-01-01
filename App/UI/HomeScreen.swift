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
                // (A plain button right here: one in a view of its own isn't touched in this bar.)
                if sync.driving != nil || !sync.players.isEmpty { Button { sync.press() } label: { Image(systemName: "desktopcomputer").symbolVariant(sync.driving != nil ? .fill : .none).foregroundStyle(sync.driving != nil ? p.accent : p.text) }.accessibilityLabel(t("Devices")).accessibilityIdentifier("devices") }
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
                    if all.isEmpty { app.tell(t("Play or like a few songs first, and your mixes appear here")) } else { stage.all(all, shuffled: true) }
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

/// Albums that fit you, as a stack of covers, and what's to say about the one in front.
private struct Spotlight: View {
    let spots: [Spot]
    /// The one in front.
    @State private var now = 0
    @Environment(\.look) private var p

    var body: some View {
        let n = min(now, spots.count - 1)
        VStack(spacing: 0) {
            Deck(spots: spots, now: $now).aspectRatio(1 / 0.68, contentMode: .fit)
            Group {
                // Which one it is: the lit dot is long.
                HStack(spacing: 6) { ForEach(spots.indices, id: \.self) { i in Capsule().fill(p.accent.opacity(i == n ? 1 : 0.28)).frame(width: i == n ? 20 : 6, height: 6) } }.padding(.top, 16).accessibilityHidden(true)
                SpotWords(spot: spots[n], n: n).id(n).transition(.asymmetric(insertion: .offset(x: 28).combined(with: .opacity), removal: .opacity)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, SIDE).padding(.top, 14)
            }
            .animation(.spring(duration: 0.45, bounce: 0.12), value: n)
        }
        .sensoryFeedback(.selection, trigger: n)
    }
}

/// A page at a time. A fifth of the way is enough to go on, or a flick; the phone itself wants half of it.
private struct Leaf: ScrollTargetBehavior {
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let wide = max(context.containerSize.width, 1), from = (context.originalTarget.rect.minX / wide).rounded(), gone = target.rect.minX / wide - from
        let last = max((context.contentSize.width / wide).rounded() - 1, 0), to = gone > 0.18 ? from + 1 : gone < -0.18 ? from - 1 : from
        target.rect.origin.x = min(max(to, 0), last) * wide
    }
}

/// The stack: the front cover goes aside with the finger, and the ones behind it come forward as much as it's gone. What the finger really moves is
/// a row of empty pages in front of them, so it scrolls like everything else, and a tap is a tap.
private struct Deck: View {
    let spots: [Spot]
    @Binding var now: Int
    /// How far it's scrolled, in covers.
    @State private var at: CGFloat = 0
    @State private var page: Int? = 0
    @Environment(\.flight) private var flight

    var body: some View {
        GeometryReader { g in
            let wide = g.size.width, side = min(wide * 0.62, 290), left = (wide - side * 1.36) / 2
            ZStack(alignment: .topLeading) {
                ForEach(spots.indices, id: \.self) { i in record(i, side, left) }
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(spots.indices, id: \.self) { i in
                            Color.clear.contentShape(.rect).frame(width: wide, height: g.size.height)
                                .onTapGesture { place in if place.x < left + side { app.open(spots[i].tile, from: "spot/\(i)") } else if i < spots.count - 1 { withAnimation(.spring(duration: 0.5, bounce: 0.1)) { page = i + 1 } } }
                                .menu(spots[i].tile).accessibilityLabel("\(spots[i].tile.title), \(spots[i].tile.by)").accessibilityAddTraits(.isButton)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(Leaf()).scrollPosition(id: $page).scrollIndicators(.hidden)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x / max($0.containerSize.width, 1) } action: { _, x in
                    at = x
                    let n = Int(x.rounded()).clamped(0, spots.count - 1)
                    if n != now { now = n }
                }
                // (In front of all the covers, whichever of them is on top.)
                .zIndex(1000).accessibilityIdentifier("deck")
            }
        }
    }

    /// Between two places in the stack, as far as it's come.
    private static func between(_ all: [CGFloat], _ d: CGFloat) -> CGFloat { let d = d.clamped(0, CGFloat(all.count - 1)), i = min(Int(d), all.count - 2), v = d - CGFloat(i); return all[i] + (all[i + 1] - all[i]) * v }

    private func record(_ i: Int, _ side: CGFloat, _ left: CGFloat) -> some View {
        // 0 in front, 1 the one behind it; below 0 it's on its way out.
        let d = CGFloat(i) - at, k = Deck.between([1, 0.83, 0.68, 0.56], d), beyond = Deck.between([0, 0.19, 0.36, 0.38], d), shade = Deck.between([0, 0.38, 0.62, 0.8], d)
        let gone: CGFloat = min(d, 0) * (left + side + 30), x: CGFloat = left + side * (1 + beyond) - side * (1 + k) / 2 + gone
        return Cover(url: spots[i].tile.image, px: 800).overlay { Color.black.opacity(Double(shade)) }.frame(width: side, height: side).clipShape(.rect(cornerRadius: 24, style: .continuous)).flies("spot/\(i)", flight, radius: 24)
            .scaleEffect(k).shadow(color: .black.opacity(abs(d) < 1 ? 0.32 : 0), radius: 16, y: 9).rotationEffect(.degrees(Double(min(d, 0)) * 5), anchor: .bottom).offset(x: x, y: 8)
            .opacity(d > 2 ? Double(3 - d).clamped(0, 1) : 1).zIndex(Double(spots.count - i)).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// What it is, who it's by, and what can be done with it.
private struct SpotWords: View {
    let spot: Spot, n: Int
    @Environment(\.look) private var p
    var body: some View {
        let a = spot
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) { ForEach([a.kind, a.out, a.style].filter { !$0.isEmpty }, id: \.self) { Tag(text: $0) } }
            Button { app.open(a.tile, from: "spot/\(n)") } label: {
                Text(a.tile.title).font(type(size(a.tile.title.count), 700, wide: 1.16)).tracking(-0.4).foregroundStyle(p.accent).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
            }
            .buttonStyle(.press(0.98)).accessibilityIdentifier("spot").padding(.top, 10)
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
                GlassEffectContainer(spacing: 8) { HStack(spacing: 8) { Round("play.fill", t("Play them all"), size: 40) { stage.all(app.hot, shuffled: false) }; Round("shuffle", t("Shuffle play"), size: 40) { stage.all(app.hot, shuffled: true) } } }.padding(.trailing, 16).opacity(songs.isEmpty ? 0 : 1).animation(.smooth, value: songs.isEmpty)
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
