// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import AppIntents
import SwiftUI
import WidgetKit

@main struct Widgets: WidgetBundle { var body: some Widget { SongWidget() } }

/// The playing song on the Home Screen and the Lock Screen: its cover, how far it is, and the keys.
struct SongWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Now.kind, provider: Source()) { SongView(m: $0) }
            .configurationDisplayName("Yield").description(Text("The song that's playing, how far it is, and the keys to control it."))
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline]).contentMarginsDisabled()
    }
}

struct Moment: TimelineEntry { let date: Date; let now: Now; let cover: UIImage? }

struct Source: TimelineProvider {
    private func moment(_ n: Now, _ d: Date = .now) -> Moment { Moment(date: d, now: n, cover: n.cover.isEmpty ? nil : Now.folder.flatMap { UIImage(contentsOfFile: $0.appendingPathComponent(n.cover).path) }) }
    func placeholder(in c: Context) -> Moment { var n = Now(); n.title = "Yield"; n.length = 200; n.position = 70; return Moment(date: .now, now: n, cover: nil) }
    func getSnapshot(in c: Context, completion: @escaping (Moment) -> Void) { completion(moment(Now.read())) }
    func getTimeline(in c: Context, completion: @escaping (Timeline<Moment>) -> Void) {
        let n = Now.read()
        var all = [moment(n)]
        // The app says when something else plays. If it doesn't (it was closed), the song just ends.
        if n.playing, n.length > 0, n.span.upperBound > .now { var e = n; e.playing = false; e.position = n.length; e.at = n.span.upperBound; all.append(moment(e, n.span.upperBound.addingTimeInterval(4))) }
        completion(Timeline(entries: all, policy: .never))
    }
}

extension Color { init(hex v: UInt32) { self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) } }

struct SongView: View {
    let m: Moment
    @Environment(\.widgetFamily) private var family
    var body: some View {
        Group {
            switch family {
            case .systemSmall: Small(m: m)
            case .systemLarge: Large(m: m)
            case .accessoryRectangular: Lines(m: m)
            case .accessoryCircular: Ring(m: m)
            case .accessoryInline: Label(m.now.title.isEmpty ? m.now.nothing : "\(m.now.title) · \(m.now.artist)", systemImage: m.now.playing ? "waveform" : "pause.fill")
            default: Medium(m: m)
            }
        }
        .widgetURL(URL(string: "yield://player"))
        .containerBackground(for: .widget) { LinearGradient(colors: [Color(hex: m.now.top), Color(hex: m.now.bottom)], startPoint: .topLeading, endPoint: .bottomTrailing) }
    }
}

// MARK: - on the Home Screen

private struct Medium: View {
    let m: Moment
    var body: some View {
        HStack(spacing: 15) {
            Picture(m: m, radius: 17)
            VStack(alignment: .leading, spacing: 0) {
                Words(now: m.now, size: 17)
                Spacer(minLength: 4)
                Far(now: m.now)
                Spacer(minLength: 2)
                Keys(now: m.now, size: 40).frame(maxWidth: .infinity)
            }
        }
        .padding(15)
    }
}
private struct Small: View {
    let m: Moment
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) { Picture(m: m, radius: 13).frame(width: 62, height: 62); Spacer(); Key(sign: m.now.playing ? "pause.fill" : "play.fill", size: 40, act: ToggleSong(), label: "Play or pause") }
            Spacer(minLength: 6)
            Words(now: m.now, size: 15)
            Line(now: m.now).padding(.top, 9)
        }
        .padding(15)
    }
}
private struct Large: View {
    let m: Moment
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Picture(m: m, radius: 22).frame(maxWidth: .infinity)
            Words(now: m.now, size: 20).padding(.top, 14)
            Far(now: m.now).padding(.top, 10)
            Keys(now: m.now, size: 50).frame(maxWidth: .infinity).padding(.top, 8)
        }
        .padding(18)
    }
}

private struct Picture: View {
    let m: Moment, radius: CGFloat
    var body: some View {
        Color.white.opacity(0.12).aspectRatio(1, contentMode: .fit)
            // (In its own colors also when the Home Screen is tinted or clear.)
            .overlay { if let c = m.cover { Image(uiImage: c).resizable().widgetAccentedRenderingMode(.fullColor).aspectRatio(contentMode: .fill) } else { Image(systemName: "music.note").font(.system(size: 26, weight: .semibold)).foregroundStyle(.white.opacity(0.5)) } }
            .clipShape(.rect(cornerRadius: radius, style: .continuous))
    }
}
private struct Words: View {
    let now: Now, size: CGFloat
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(now.title.isEmpty ? now.nothing : now.title).font(.system(size: size, weight: .bold)).foregroundStyle(.white).widgetAccentable()
            if !now.artist.isEmpty { Text(now.artist).font(.system(size: size * 0.8, weight: .medium)).foregroundStyle(.white.opacity(0.7)) }
        }
        .lineLimit(1).minimumScaleFactor(0.85)
    }
}

/// How far the song is. While it plays the phone moves it on by itself, without waking anything.
private struct Line: View {
    let now: Now
    var body: some View {
        Group { if now.playing, now.length > 0 { ProgressView(timerInterval: now.span, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() } } else { ProgressView(value: now.length > 0 ? min(now.position / now.length, 1) : 0) } }
            .progressViewStyle(.linear).tint(.white).labelsHidden()
    }
}
private struct Far: View {
    let now: Now
    private func clock(_ s: Double) -> String { let n = Int(max(s, 0)); return "\(n / 60):\(String(format: "%02d", n % 60))" }
    var body: some View {
        VStack(spacing: 3) {
            Line(now: now)
            HStack {
                if now.playing, now.speed == 1, now.length > 0 { Text(timerInterval: now.span, countsDown: false).multilineTextAlignment(.leading); Spacer(); Text(timerInterval: now.span, countsDown: true).multilineTextAlignment(.trailing) }
                else { Text(clock(now.position)); Spacer(); Text(clock(now.length)) }
            }
            .font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.6))
        }
    }
}

private struct Keys: View {
    let now: Now, size: CGFloat
    var body: some View {
        HStack(spacing: size * 0.55) {
            Key(sign: "backward.fill", size: size * 0.86, act: SongBefore(), label: "Previous song")
            Key(sign: now.playing ? "pause.fill" : "play.fill", size: size, act: ToggleSong(), label: "Play or pause")
            Key(sign: "forward.fill", size: size * 0.86, act: NextSong(), label: "Next song")
        }
    }
}
private struct Key<I: AppIntent>: View {
    let sign: String, size: CGFloat, act: I, label: LocalizedStringKey
    var body: some View {
        Button(intent: act) { Image(systemName: sign).font(.system(size: size * 0.43, weight: .bold)).foregroundStyle(.white).contentTransition(.symbolEffect(.replace)).frame(width: size, height: size).background(.white.opacity(0.16), in: .circle).contentShape(.circle) }
            .buttonStyle(.plain).accessibilityLabel(Text(label))
    }
}

// MARK: - on the Lock Screen

private struct Lines: View {
    let m: Moment
    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(m.now.title.isEmpty ? m.now.nothing : m.now.title).font(.system(size: 15, weight: .bold)).widgetAccentable()
                if !m.now.artist.isEmpty { Text(m.now.artist).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary) }
                Line(now: m.now)
            }
            .lineLimit(1)
            Button(intent: ToggleSong()) { Image(systemName: m.now.playing ? "pause.fill" : "play.fill").font(.system(size: 18, weight: .bold)).frame(width: 32, height: 40) }.buttonStyle(.plain).accessibilityLabel(Text("Play or pause"))
        }
    }
}
private struct Ring: View {
    let m: Moment
    var body: some View {
        let n = m.now
        Button(intent: ToggleSong()) {
            ZStack {
                AccessoryWidgetBackground()
                Group { if n.playing, n.length > 0 { ProgressView(timerInterval: n.span, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() } } else { ProgressView(value: n.length > 0 ? min(n.position / n.length, 1) : 0) } }.progressViewStyle(.circular)
                Image(systemName: n.playing ? "pause.fill" : "play.fill").font(.system(size: 20, weight: .bold)).widgetAccentable()
            }
        }
        .buttonStyle(.plain).accessibilityLabel(Text("Play or pause"))
    }
}
