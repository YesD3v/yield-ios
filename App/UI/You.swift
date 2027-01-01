// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

/// What was played, added up.
struct Sums: Sendable {
    var artists: [(String, Int)] = [], songs: [(Track, Int)] = [], album: (Track, Int)?, styles: [(String, Double)] = []

    static func of(_ all: [Listen], _ library: [Track]) -> Sums {
        let known = Dictionary(library.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        var artists: [String: Int] = [:], spelled: [String: String] = [:], songs: [String: Int] = [:], one: [String: Track] = [:], albums: [String: Int] = [:], ofAlbum: [String: Track] = [:], styles: [String: Int] = [:]
        for l in all where l.seconds >= 30 || l.fraction >= 0.5 {
            for n in names(l.artist) where n.lowercased() != "unknown artist" { let low = n.lowercased(); artists[low, default: 0] += 1; if spelled[low] == nil { spelled[low] = n } }
            songs[l.key, default: 0] += 1
            let s = one[l.key] ?? known[l.key] ?? songOf(l)
            one[l.key] = s
            if !s.album.isEmpty, s.album != "YouTube" { let k = "\(s.album.lowercased())|\(s.primaryArtist.lowercased())"; albums[k, default: 0] += 1; if ofAlbum[k] == nil { ofAlbum[k] = s } }
            if let k = Styles.of(l.artist) { styles[k, default: 0] += 1 }
        }
        func most(_ m: [String: Int], _ n: Int) -> [(String, Int)] { m.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(n).map { ($0.key, $0.value) } }
        let every = Double(max(styles.values.reduce(0, +), 1))
        return Sums(artists: most(artists, 5).map { (spelled[$0.0] ?? $0.0, $0.1) }, songs: most(songs, 5).compactMap { k, n in one[k].map { ($0, n) } }, album: most(albums, 1).first.flatMap { k, n in ofAlbum[k].map { ($0, n) } }, styles: most(styles, 5).map { ($0.0, Double($0.1) / every) })
    }
}
func month(_ iso: String) -> String { let p = iso.cut("-"); guard p.count > 1, let m = Int(p[1]), let name = Explore.MONTHS[safe: m - 1] else { return "" }; return "\(t(name)) \(p[0])" }

/// You: how much was played, and who and what the most.
struct YouPage: View {
    @State private var you: Sums? = nil
    /// The numbers count up as the page opens.
    @State private var up = 0.0
    @Environment(\.look) private var p

    var body: some View {
        let from = month(stats.since), h = stats.seconds / 3600
        VStack(alignment: .leading, spacing: 0) {
            Text(from.isEmpty ? t("What you play shows up here") : tf("What you've played since {0}", from)).font(type(14)).foregroundStyle(p.subtle)
            HStack(alignment: .top) {
                number(h, "hours listened", tenths: h < 10); Spacer(); number(Double(stats.plays), "songs played"); Spacer(); number(Double(stats.songs.count), "different songs")
            }
            .padding(.vertical, 16)
        }
        .padding(.horizontal, SIDE)
        .task(id: app.heard.count) {
            stats.open()
            let h = app.heard, l = app.everySong
            you = await Task.detached { Sums.of(h, l) }.value
            withAnimation(.easeOut(duration: 1.1)) { up = 1 }
        }
        if let you {
            if you.songs.isEmpty { Board { Words(t("Nothing here yet. Play some music, and your top artists, songs, album and styles appear.")) } } else {
                artists(you); songs(you)
                if let (s, n) = you.album { album(s, n) }
                if !you.styles.isEmpty { styles(you) }
            }
        }
    }

    private func number(_ n: Double, _ what: String, tenths: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) { Counting(value: n * up, tenths: tenths).font(type(33, 700, wide: 1.12)).foregroundStyle(p.accent); Text(t(what)).font(type(12.5, 600)).foregroundStyle(p.subtle) }
    }
    private struct Counting: View, Animatable {
        var value: Double
        let tenths: Bool
        var animatableData: Double { get { value } set { value = newValue } }
        var body: some View { Text(tenths ? String(format: "%.1f", value) : thousands(Int(value.rounded()))).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6) }
    }

    private func artists(_ y: Sums) -> some View {
        Board("Top artists") {
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(y.artists.prefix(4).enumerated()), id: \.offset) { i, a in
                    Button { app.open(Credit(name: a.0, id: nil)) } label: {
                        VStack(spacing: 1) {
                            Cover(url: app.face(a.0), px: 240).frame(width: CGFloat(76 - i * 5), height: CGFloat(76 - i * 5)).clipShape(.circle).frame(width: 76, height: 76)
                                .overlay(alignment: .bottom) { Text("\(i + 1)").font(type(11.5, 700)).foregroundStyle(i == 0 ? p.onAccent : p.text).frame(width: 23, height: 23).background(i == 0 ? p.accent : p.floor, in: .circle).offset(y: 7) }
                            Text(a.0).font(type(13, 700)).foregroundStyle(p.text).lineLimit(1).padding(.top, 13)
                            Text(tf("{0} plays", thousands(a.1))).font(type(11.5)).foregroundStyle(p.subtle).lineLimit(1)
                        }
                        .padding(.horizontal, 4)
                    }
                    .buttonStyle(.press(0.94)).frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 18).padding(.horizontal, 8)
        }
    }
    private func songs(_ y: Sums) -> some View {
        let best = Double(max(y.songs.first?.1 ?? 1, 1)), all = y.songs.map(\.0)
        return Board("Top songs") {
            ForEach(Array(y.songs.enumerated()), id: \.element.0.key) { i, x in
                Button { if !stage.staysSilent(all[i]) { stage.list(all, i) } } label: {
                    HStack(spacing: 12) {
                        Text("\(i + 1)").font(type(14, 700)).foregroundStyle(i == 0 ? p.accent : p.subtle).frame(width: 14)
                        SongCover(song: x.0).frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 0) { Text(x.0.title).font(type(14.5, 700)).foregroundStyle(p.text); Text(x.0.artist).font(type(12.5)).foregroundStyle(p.subtle) }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        Bar(part: Double(x.1) / best * up, faint: 0.45).frame(width: 52, height: 6)
                        Text(thousands(x.1)).font(type(13, 700)).monospacedDigit().foregroundStyle(p.text).frame(width: 34, alignment: .trailing)
                    }
                    .padding(.horizontal, 16).frame(height: 62)
                }
                .buttonStyle(.press(0.98)).menu(x.0)
            }
        }
    }
    private func album(_ s: Track, _ n: Int) -> some View {
        Board("Most played album") {
            Button { app.openAlbum(s) } label: {
                HStack(spacing: 14) {
                    // Its record looks out behind the cover.
                    ZStack(alignment: .leading) {
                        ZStack { Circle().fill(Color(white: 0.04)); ForEach([72.0, 58, 44], id: \.self) { Circle().stroke(.white.opacity(0.08)).frame(width: $0, height: $0) } }.frame(width: 86, height: 86).offset(x: 34).rotationEffect(.degrees(up * 90))
                        SongCover(song: s, px: 300).frame(width: 92, height: 92).clipShape(.rect(cornerRadius: 15, style: .continuous))
                    }
                    .frame(width: 122, height: 92, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) { Text(s.album).font(type(18, 800)).foregroundStyle(p.text).lineLimit(2); Text(s.primaryArtist).font(type(13.5)).foregroundStyle(p.subtle).lineLimit(1); Text(tf("{0} plays", thousands(n))).font(type(12.5, 700)).foregroundStyle(p.accent) }.multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.faint)
                }
                .padding(15)
            }
            .buttonStyle(.press(0.98))
        }
    }
    private func styles(_ y: Sums) -> some View {
        Board("Your styles") {
            VStack(spacing: 0) { ForEach(y.styles, id: \.0) { n, part in HStack(spacing: 10) { Text(t(n)).font(type(13.5, 700)).foregroundStyle(p.text).lineLimit(1).frame(width: 108, alignment: .leading); Bar(part: part / y.styles[0].1 * up, faint: 0.35).frame(height: 10); Text("\(Int((part * 100 * up).rounded()))%").font(type(13, 700)).monospacedDigit().foregroundStyle(p.subtle).frame(width: 42, alignment: .trailing) }.frame(height: 34) } }.padding(.horizontal, 16).padding(.vertical, 9)
        }
    }
    private struct Bar: View {
        let part: Double, faint: Double
        @Environment(\.look) private var p
        var body: some View { GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(p.raised); Capsule().fill(LinearGradient(colors: [p.accent.opacity(faint), p.accent], startPoint: .leading, endPoint: .trailing)).frame(width: max(g.size.width * part.clamped(0, 1), g.size.height)) } } }
    }
}
