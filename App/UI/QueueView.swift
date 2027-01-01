// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

/// What comes next, and pulled down what was played. A row is held to move it, and wiped away to take it out.
struct QueueView: View {
    let low: CGFloat
    @Environment(\.look) private var p

    /// (The same song can come more than once. Counted from the end, so the others keep their names when the first is played.)
    private static func named(_ all: [Play.Coming]) -> [(String, Play.Coming)] { var times: [String: Int] = [:]; return all.reversed().map { c in times[c.song.key, default: 0] += 1; return ("next \(c.song.key) \(times[c.song.key]!)", c) }.reversed() }

    var body: some View {
        let played = Array(stage.history.reversed()), coming = QueueView.named(stage.coming(400)), finding = stage.looking && coming.isEmpty, picked = finding || coming.first.map { stage.isFound($0.1) } == true
        ScrollViewReader { reader in
            List {
                if !played.isEmpty {
                    label(t("Recently played")).bare()
                    ForEach(Array(played.enumerated()), id: \.element.key) { _, s in QueueRow(song: s) { stage.list([s], 0, picked: true) }.opacity(0.55).menu(s).bare() }
                }
                HStack(spacing: 2) {
                    label(t(picked ? "Songs you might like" : "Up next"))
                    Spacer()
                    // Songs like these go on when it runs out.
                    let on = app.set.taste.keepPlaying
                    tool("infinity", t("Keep playing"), on) { app.change { $0.taste.keepPlaying.toggle() }; app.tell(t(app.set.taste.keepPlaying ? "When the queue runs out, songs picked for you go on" : "The music stops when the queue runs out")) }
                    if !coming.isEmpty {
                        tool("text.badge.plus", t("Save the queue as a playlist"), false) { app.edit(nil, [stage.current].compactMap { $0 } + coming.map(\.1.song)) }
                        tool("trash", t("Clear the queue"), false) { withAnimation { stage.clear() } }
                    }
                }
                .padding(.trailing, 14).bare().id("head")
                if finding { GhostRows(6).bare() } else if coming.isEmpty { Text(t("Nothing queued. Hold a song down to play it next or add it to the queue.")).font(type(14)).lineSpacing(3).foregroundStyle(p.faint).padding(.horizontal, 22).padding(.vertical, 8).bare() }
                ForEach(Array(coming.enumerated()), id: \.element.0) { i, c in
                    QueueRow(song: c.1.song, found: stage.isPick(c.1.song) || stage.isFound(c.1) && i > 0 && !stage.isFound(coming[i - 1].1)) { stage.play(c.1) }
                        .contextMenu { Entries(app.menu(c.1.song) + [.line, .act("minus.circle", t("Take it out of the queue"), red: true) { stage.takeOut(c.1) }]) }.bare()
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) { Button(role: .destructive) { stage.takeOut(c.1) } label: { Label(t("Remove"), systemImage: "minus.circle") } }
                }
                .onMove { from, to in if let a = from.first { stage.move(a, to > a ? to - 1 : to) } }
            }
            .plainList().contentMargins(.bottom, low + 20, for: .scrollContent).contentMargins(.top, 6, for: .scrollContent).scrollIndicators(.hidden)
            .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14); Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 60); Color.clear.frame(height: max(low - 34, 0)) } }
            .onAppear { reader.scrollTo("head", anchor: .top) }
        }
    }

    private func label(_ s: String) -> some View { Text(s).font(type(18, 700, wide: 1.06)).foregroundStyle(p.text).padding(.leading, 22).padding(.vertical, 10).accessibilityAddTraits(.isHeader) }
    private func tool(_ icon: String, _ label: String, _ on: Bool, _ act: @escaping () -> Void) -> some View { Button(action: act) { Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(on ? p.accent : p.subtle).frame(width: 42, height: 42).contentShape(.rect) }.buttonStyle(.press(0.86)).accessibilityLabel(label) }
}

private struct QueueRow: View {
    let song: Track
    var found = false
    let tap: () -> Void
    @Environment(\.look) private var p
    var body: some View {
        let gray = app.silent(song)
        Button { if !stage.staysSilent(song) { tap() } } label: {
            HStack(spacing: 13) {
                SongCover(song: song).frame(width: 46, height: 46).clipShape(.rect(cornerRadius: 11, style: .continuous)).gray(gray)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) { Text(song.title).font(type(15.5, 600)).foregroundStyle(p.text).gray(gray); Marks(song: song, gray: gray) }
                    HStack(spacing: 4) { if found { Image(systemName: "sparkles").font(.system(size: 10, weight: .bold)).foregroundStyle(p.accent) }; Text(song.artist).font(type(13)).foregroundStyle(p.subtle).gray(gray) }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "line.3.horizontal").font(.system(size: 15, weight: .medium)).foregroundStyle(p.faint)
            }
            .padding(.horizontal, 22).frame(height: 60)
        }
        .buttonStyle(.press(0.98)).accessibilityLabel("\(song.title), \(song.artist)")
    }
}
