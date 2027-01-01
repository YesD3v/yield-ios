// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

/// How far words stay from the screen's sides.
let SIDE: CGFloat = 20

// MARK: - menus

/// A menu's entries, drawn by the phone. They're only worked out when the menu is opened: every row of every list has one.
struct Entries: View {
    let make: () -> [Entry]
    init(_ all: @autoclosure @escaping () -> [Entry]) { make = all }
    var body: some View { ForEach(Array(make().enumerated()), id: \.offset) { One($1) } }

    private struct One: View {
        let e: Entry
        init(_ e: Entry) { self.e = e }
        var body: some View {
            switch e {
            case .line: Divider()
            case .pair(let a, let b): ControlGroup { One(a); One(b) }
            case .act(let icon, let text, let about, let red, _, let act):
                Button(role: red ? .destructive : nil) { act() } label: { Name(icon: icon, text: text, about: about) }
            case .sure(let icon, let text, let asks, let act):
                // The first tap asks, and the second one is a button of its own.
                Menu { Section(asks) { Button(role: .destructive) { act() } label: { Label(t("Confirm"), systemImage: "checkmark") }; Button { } label: { Label(t("Ignore"), systemImage: "xmark") } } } label: { Name(icon: icon, text: text) }
            case .more(let icon, let text, let about, let items): Menu { Entries(items()) } label: { Name(icon: icon, text: text, about: about) }
            }
        }
    }
    private struct Name: View {
        let icon: String, text: String
        var about = ""
        var body: some View { Text(text); if !about.isEmpty { Text(about) }; if !icon.isEmpty { Image(systemName: icon) } }
    }
}

/// The three dots.
struct More: View {
    var size: CGFloat = 17
    var box: CGFloat = 40
    let items: () -> [Entry]
    @Environment(\.look) private var p
    var body: some View {
        Menu { Entries(items()) } label: { Image(systemName: "ellipsis").font(.system(size: size, weight: .semibold)).foregroundStyle(p.subtle).frame(width: box, height: box).contentShape(.rect) }.buttonStyle(.press(0.86)).accessibilityLabel(t("More"))
    }
}

extension View {
    /// Held down, it shows what can be done with a song, with the song itself over it.
    func menu(_ s: Track, inPlaylist: String? = nil) -> some View { contextMenu { Entries(app.menu(s, inPlaylist: inPlaylist)) } preview: { Preview(image: app.coverOf(s), title: s.title, line: s.artist, about: s.album == "YouTube" ? "" : s.album) } }
    func menu(_ i: Tile) -> some View {
        contextMenu { Entries(app.menu(i)) } preview: { if i.kind == .track, let s = i.song { Preview(image: app.coverOf(s), title: s.title, line: s.artist, about: s.album == "YouTube" ? "" : s.album) } else { Preview(image: i.image, title: i.title, line: i.subtitle, letters: i.kind == .mix && app.set.mixNames ? i.coverText : "", round: i.isRound) } }
    }
    func menu(_ i: LibItem) -> some View { contextMenu { Entries(app.menu(i)) } preview: { if let icon = i.icon { SignCover(icon: icon).frame(width: 220, height: 220) } else { Preview(image: i.group == 3 ? app.face(i.title) : i.image, title: i.title, line: i.subtitle, round: i.group == 3) } } }
}
/// What a menu is about, drawn over it.
private struct Preview: View {
    let image: String?, title: String, line: String
    var about = "", letters = "", round = false
    var body: some View {
        HStack(spacing: 14) {
            Cover(url: image, px: 300, words: false).overlay { if !letters.isEmpty { CoverLetters(text: letters) } }.frame(width: 84, height: 84).clipShape(round ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: 14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(type(17, 700)).lineLimit(2)
                if !line.isEmpty { Text(line).font(type(14)).foregroundStyle(.secondary).lineLimit(1) }
                if !about.isEmpty { Text(about).font(type(13)).foregroundStyle(.tertiary).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .padding(14).frame(width: 330)
    }
}

// MARK: - words

/// A heading: in Halftone its last word (the last two, when there are four or more) is in the accent color.
struct Heading: View {
    let text: String
    var size: CGFloat = 22
    var lines = 2
    @Environment(\.look) private var p
    init(_ text: String, _ size: CGFloat = 22, lines: Int = 2) { self.text = text; self.size = size; self.lines = lines }
    var body: some View {
        let w = text.words, tail = p.glass ? 0 : w.count >= 4 ? 2 : w.count >= 2 ? 1 : 0
        (Text(w.dropLast(tail).joined(separator: " ") + (tail > 0 ? " " : "")).foregroundStyle(p.text) + Text(w.suffix(tail).joined(separator: " ")).foregroundStyle(p.accent)).font(heading(size)).tracking(-size * 0.01).lineLimit(lines).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
    }
}

/// Words that don't fit in their place travel to their end, stay there for a moment, and come back. `on`: only while something plays, say.
struct Moving: View {
    let text: String, font: Font, color: Color
    var on = true
    @State private var place: CGFloat = 0
    @State private var full: CGFloat = 0
    @State private var x: CGFloat = 0
    init(_ text: String, _ font: Font, _ color: Color, on: Bool = true) { self.text = text; self.font = font; self.color = color; self.on = on }

    var body: some View {
        let over = max(full - place, 0)
        Text(text).font(font).lineLimit(1).opacity(0).onGeometryChange(for: CGFloat.self) { $0.size.width } action: { place = $0 }
            .overlay(alignment: .leading) { Text(text).font(font).foregroundStyle(color).lineLimit(1).fixedSize().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { full = $0 }.offset(x: x) }
            // Where there's more of them, they fade out.
            .mask {
                if over > 1.5 {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.black.opacity(x < 0 ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                        Color.black
                        LinearGradient(colors: [.black, .black.opacity(x > -over ? 0 : 1)], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                    }
                } else { Color.black.padding(-20) }
            }
            .task(id: "\(on) \(Int(over)) \(text)") {
                if over < 1.5 || !on { if x != 0 { withAnimation(.smooth(duration: 0.32)) { x = 0 } }; return }
                let way = Animation.timingCurve(0.25, 0.08, 0.75, 0.92, duration: max(over * 0.034, 0.9)), long = max(over * 0.034, 0.9)
                x = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1.9)); if Task.isCancelled { return }
                    withAnimation(way) { x = -over }
                    try? await Task.sleep(for: .seconds(long + 1.5)); if Task.isCancelled { return }
                    withAnimation(way) { x = 0 }
                    try? await Task.sleep(for: .seconds(long))
                }
            }
            .accessibilityLabel(text)
    }
}

/// The small E of explicit songs.
struct Explicit: View {
    @Environment(\.look) private var p
    var body: some View { Image(systemName: "e.square.fill").font(.system(size: 13 * Letters.scale)).foregroundStyle(p.faint).accessibilityLabel("Explicit") }
}

/// The same with "AI" in it, for what's made with it. (The phone has no such sign: it's drawn, as large as the E.)
struct AiMark: View {
    let says: Ai.Says
    var size: CGFloat = 13
    @Environment(\.look) private var p
    var body: some View {
        Text(verbatim: "AI").font(.system(size: size * 0.72 * Letters.scale, weight: .heavy, design: .rounded)).foregroundStyle(.black).blendMode(.destinationOut)
            .padding(.horizontal, size * 0.26 * Letters.scale).frame(height: size * 0.98 * Letters.scale)
            .background(p.faint, in: .rect(cornerRadius: size * 0.23 * Letters.scale, style: .continuous)).compositingGroup().fixedSize().accessibilityLabel(t(says.why))
    }
}
/// The mark on a cover.
struct AiChip: View {
    let says: Ai.Says
    @Environment(\.look) private var p
    var body: some View { AiMark(says: says).padding(.horizontal, 6).padding(.vertical, 5).background(p.floor.opacity(0.82), in: .rect(cornerRadius: 9, style: .continuous)).padding(7) }
}
/// What stands behind a song's title: that it's explicit, and that it's made with AI. YouTube is asked for its label here, once the song has been in sight for a moment.
struct Marks: View {
    let song: Track
    var gray = false
    /// Also that it plays from a lossless file: in the player.
    var lossless = false
    @Environment(\.look) private var p
    var body: some View {
        HStack(spacing: 5) {
            if song.explicit == true { Explicit().gray(gray) }
            if let says = app.ai(song) { AiMark(says: says) }
            if lossless, app.set.lossless, let kind = Local.lossless(song) { Emblem.lossless.fill(p.accent).frame(width: 19, height: 19).accessibilityLabel("\(t("Lossless")): \(kind)") }
        }
        .task(id: song.key) { try? await Task.sleep(for: .milliseconds(400)); if !Task.isCancelled { Ai.look(song, app.lookedFor) } }
    }
}
extension View {
    /// What's made with AI is gray; its mark isn't.
    func gray(_ on: Bool) -> some View { opacity(on ? 0.42 : 1) }
}

/// "2 hr 14 min"
func longOf(_ songs: [Track]) -> String {
    let s = songs.reduce(0) { $0 + $1.duration }
    if s < 60 { return "" }
    let m = Int((s / 60).rounded())
    return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
}
/// "601K subscribers" comes in English.
func inWords(_ s: String) -> String { for w in ["monthly listeners", "monthly audience", "subscribers"] where s.hasSuffix(w) { return s.without(suffix: w) + t(w) }; return s }

// MARK: - buttons

/// A round button that floats over things.
struct Round: View {
    let icon: String, label: String
    var size: CGFloat = 44
    var strong = false, on = false, busy = false
    let act: () -> Void
    @Environment(\.look) private var p
    init(_ icon: String, _ label: String, size: CGFloat = 44, strong: Bool = false, on: Bool = false, busy: Bool = false, act: @escaping () -> Void) { self.icon = icon; self.label = label; self.size = size; self.strong = strong; self.on = on; self.busy = busy; self.act = act }
    var body: some View {
        Button(action: act) {
            Group { if busy { ProgressView().controlSize(.small).tint(p.text) } else { Image(systemName: icon).font(.system(size: size * 0.4, weight: .semibold)).contentTransition(.symbolEffect(.replace)) } }
                .foregroundStyle(strong || on ? p.onAccent : p.glass ? p.text : p.accent).frame(width: size, height: size).contentShape(.circle)
                .plate(.circle, p, tint: strong || on ? p.accent : p.glass ? nil : Color(p.ink.alpha(p.light ? 0.12 : 0.16)), touch: true)
        }
        .buttonStyle(.press(p.glass && !p.flat ? 1 : 0.92)).accessibilityLabel(label)
    }
}

/// A button with words: filled with the accent color, or quiet.
struct Pill: View {
    let text: String
    var icon: String?
    var strong = false, high: CGFloat = 46, size: CGFloat = 15.5, wide = false
    let act: () -> Void
    @Environment(\.look) private var p
    init(_ text: String, _ icon: String? = nil, strong: Bool = false, high: CGFloat = 46, size: CGFloat = 15.5, wide: Bool = false, act: @escaping () -> Void) { self.text = text; self.icon = icon; self.strong = strong; self.high = high; self.size = size; self.wide = wide; self.act = act }
    var body: some View {
        Button(action: act) {
            HStack(spacing: 8) { if icon == "play.fill" || icon == "pause.fill" { PlaySign(on: icon == "pause.fill", size: size * 1.24, color: strong ? p.onAccent : p.glass ? p.text : p.accent).padding(.trailing, -2) } else if let icon { Image(systemName: icon).font(.system(size: size, weight: .bold)).contentTransition(.symbolEffect(.replace)) }; Text(text).font(type(size, 700)).lineLimit(1).minimumScaleFactor(0.75) }
                .foregroundStyle(strong ? p.onAccent : p.glass ? p.text : p.accent).padding(.horizontal, high * 0.42).frame(height: high).frame(maxWidth: wide ? .infinity : nil).contentShape(.capsule)
                .plate(.capsule, p, tint: strong ? p.accent : p.glass ? nil : Color(p.ink.alpha(p.light ? 0.12 : 0.16)), touch: true)
        }
        .buttonStyle(.press(p.glass && !p.flat ? 1 : 0.95))
    }
}

/// One of a few choices.
struct Chip: View {
    let text: String
    var icon: String?
    let on: Bool
    let act: () -> Void
    @Environment(\.look) private var p
    init(_ text: String, _ icon: String? = nil, on: Bool, act: @escaping () -> Void) { self.text = text; self.icon = icon; self.on = on; self.act = act }
    var body: some View {
        Button(action: act) {
            HStack(spacing: 6) { if let icon { Image(systemName: icon).font(.system(size: 12.5, weight: .semibold)) }; Text(text).font(type(14, 600)).lineLimit(1).fixedSize() }
                .foregroundStyle(on ? p.onAccent : p.text).padding(.horizontal, 14).frame(height: 36).contentShape(.capsule).plate(.capsule, p, tint: on ? p.accent : nil, touch: true)
        }
        .buttonStyle(.press(p.glass && !p.flat ? 1 : 0.95)).accessibilityAddTraits(on ? .isSelected : [])
    }
}
/// Chips that go on sideways.
struct Chips<C: View>: View {
    @ViewBuilder let content: C
    var body: some View { ScrollView(.horizontal) { GlassEffectContainer(spacing: 8) { HStack(spacing: 8) { content }.padding(.horizontal, SIDE).padding(.vertical, 6) } }.scrollIndicators(.hidden).scrollClipDisabled() }
}

/// The heart: it beats when a song is liked.
struct Heart: View {
    let song: Track
    var size: CGFloat = 22
    var box: CGFloat = 44
    @Environment(\.look) private var p
    var body: some View {
        let on = stage.isLiked(song)
        Button { stage.toggleLike(song) } label: {
            Image(systemName: on ? "heart.fill" : "heart").font(.system(size: size, weight: .semibold)).foregroundStyle(on ? p.accent : p.text).contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce, options: .speed(1.3), value: on).frame(width: box, height: box).contentShape(.rect)
        }
        .buttonStyle(.press(0.85)).sensoryFeedback(.impact(weight: .medium), trigger: on) { $1 && !$0 }.accessibilityLabel(t(on ? "Remove from Liked Songs" : "Add to Liked Songs"))
    }
}

/// Whether something is picked.
struct Check: View {
    let on: Bool
    @Environment(\.look) private var p
    var body: some View { Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 23, weight: .medium)).symbolRenderingMode(.palette).foregroundStyle(on ? p.onAccent : p.faint, on ? p.accent : p.faint).contentTransition(.symbolEffect(.replace)) }
}

// MARK: - what stands in while something loads

/// Soft shapes where things will be; they breathe.
struct Ghost: View {
    var w: CGFloat?
    var h: CGFloat
    var radius: CGFloat = 8
    @State private var on = false
    @Environment(\.look) private var p
    init(_ w: CGFloat? = nil, _ h: CGFloat, radius: CGFloat = 8) { self.w = w; self.h = h; self.radius = radius }
    var body: some View { RoundedRectangle(cornerRadius: radius).fill(p.text.opacity(on ? 0.1 : 0.035)).frame(width: w, height: h).onAppear { withAnimation(.easeInOut(duration: 0.85).repeatForever()) { on = true } } }
}
struct GhostShelf: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Ghost(170, 22); Ghost(230, 12)
            HStack(spacing: 14) { ForEach(0..<3) { _ in VStack(alignment: .leading, spacing: 8) { Ghost(152, 152, radius: 18); Ghost(110, 13); Ghost(80, 11) } } }.padding(.top, 5)
        }
        .padding(.leading, SIDE).padding(.top, 28).frame(maxWidth: .infinity, alignment: .leading).clipped()
    }
}
struct GhostRows: View {
    let n: Int
    var number = false
    init(_ n: Int, number: Bool = false) { self.n = n; self.number = number }
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<n, id: \.self) { i in HStack(spacing: 13) { if number { Ghost(18, 18).padding(.trailing, 6) } else { Ghost(48, 48, radius: 10) }; VStack(alignment: .leading, spacing: 7) { Ghost(CGFloat(130 + i * 37 % 90), 14); Ghost(CGFloat(80 + i * 53 % 60), 11) }; Spacer() }.frame(height: 62).padding(.horizontal, SIDE) }
        }
    }
}

/// Nothing can be shown, and why.
struct Nothing: View {
    let icon: String, title: String
    var about = "", button: String?
    var act: () -> Void = {}
    @Environment(\.look) private var p
    init(_ icon: String, _ title: String, _ about: String = "", button: String? = nil, act: @escaping () -> Void = {}) { self.icon = icon; self.title = title; self.about = about; self.button = button; self.act = act }
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 46, weight: .medium)).foregroundStyle(p.accent).padding(.bottom, 10)
            if !title.isEmpty { Text(title).font(heading(20)).foregroundStyle(p.text) }
            if !about.isEmpty { Text(about).font(type(14.5)).lineSpacing(3).foregroundStyle(p.subtle) }
            if let button { Pill(button, strong: true, act: act).padding(.top, 12) }
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.horizontal, 36).padding(.vertical, 48)
    }
}

// MARK: - settings

/// Settings that belong together, on one plate, with a line between each and the next.
struct Board<C: View>: View {
    var title = ""
    @ViewBuilder let content: C
    @Environment(\.look) private var p
    init(_ title: String = "", @ViewBuilder content: () -> C) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !title.isEmpty { Text(t(title)).font(type(17, 700, wide: 1.08)).foregroundStyle(p.text).padding(.leading, 8).accessibilityAddTraits(.isHeader) }
            VStack(spacing: 0) {
                Group(subviews: content) { all in
                    ForEach(Array(all.enumerated()), id: \.element.id) { i, row in
                        if i > 0 { Rectangle().fill(p.divider).frame(height: 0.7).padding(.leading, 56).padding(.trailing, 16) }
                        row
                    }
                }
            }
            .environment(\.look, p.onPlate).slab(26, p)
        }
        .padding(.horizontal, 16).padding(.top, title.isEmpty ? 14 : 26)
    }
}

/// A line of settings: a sign, its name, what it does, and at the right what's set.
struct SetRow<T: View>: View {
    let icon: String, title: String, about: String
    @ViewBuilder let tail: T
    @Environment(\.look) private var p
    init(_ icon: String, _ title: String, _ about: String = "", @ViewBuilder tail: () -> T) { self.icon = icon; self.title = title; self.about = about; self.tail = tail() }
    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(p.accent).frame(width: 26).padding(.trailing, 13)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(type(15.5, 600)).foregroundStyle(p.text)
                if !about.isEmpty { Text(about).font(type(12.8)).lineSpacing(1.5).foregroundStyle(p.subtle) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            tail.padding(.leading, 12)
        }
        .padding(.leading, 17).padding(.trailing, 16).padding(.vertical, 11).frame(minHeight: 52).contentShape(.rect)
    }
}
extension SetRow where T == EmptyView { init(_ icon: String, _ title: String, _ about: String = "") { self.init(icon, title, about) { EmptyView() } } }

struct SwitchRow: View {
    let icon: String, title: String, about: String
    let on: Bool, set: (Bool) -> Void
    @Environment(\.look) private var p
    init(_ icon: String, _ title: String, _ about: String, _ on: Bool, set: @escaping (Bool) -> Void) { self.icon = icon; self.title = title; self.about = about; self.on = on; self.set = set }
    var body: some View {
        SetRow(icon, t(title), about.isEmpty ? "" : t(about)) { Toggle(t(title), isOn: Binding(get: { on }, set: set)).labelsHidden().tint(theme.lit) }.onTapGesture { set(!on) }
    }
}

struct SlideRow: View {
    let icon: String, title: String, about: String, v: Double, range: ClosedRange<Double>, step: Double, said: (Double) -> String, set: (Double) -> Void
    @State private var held: Double? = nil
    @Environment(\.look) private var p
    init(_ icon: String, _ title: String, _ about: String, _ v: Double, _ range: ClosedRange<Double>, _ step: Double, said: @escaping (Double) -> String, set: @escaping (Double) -> Void) { self.icon = icon; self.title = title; self.about = about; self.v = v; self.range = range; self.step = step; self.said = said; self.set = set }
    var body: some View {
        VStack(spacing: 0) {
            SetRow(icon, t(title), about.isEmpty ? "" : t(about)) { Text(said(held ?? v)).font(type(14, 700)).monospacedDigit().foregroundStyle(p.accent).contentTransition(.numericText()) }
            Slider(value: Binding(get: { held ?? v }, set: { x in let n = ((x / step).rounded() * step * 1000).rounded() / 1000; if n != held { held = n; set(n) } }), in: range) { on in if !on { held = nil } }
                .tint(p.accent).padding(.leading, 56).padding(.trailing, 20).padding(.bottom, 10)
        }
        .sensoryFeedback(.selection, trigger: held)
    }
}

/// Two or more choices next to each other.
struct ChoiceRow: View {
    let icon: String, title: String, about: String, at: String, all: [(String, String)], set: (String) -> Void
    init(_ icon: String, _ title: String, _ about: String, _ at: String, _ all: [(String, String)], set: @escaping (String) -> Void) { self.icon = icon; self.title = title; self.about = about; self.at = at; self.all = all; self.set = set }
    var body: some View {
        VStack(spacing: 0) {
            SetRow(icon, t(title), about.isEmpty ? "" : t(about))
            Segments(all.map { ($0.0, t($0.1)) }, at, set: set).padding(.horizontal, 14).padding(.bottom, 13)
        }
    }
}
struct Segments: View {
    let all: [(String, String)], at: String, set: (String) -> Void
    init(_ all: [(String, String)], _ at: String, set: @escaping (String) -> Void) { self.all = all; self.at = at; self.set = set }
    var body: some View { Picker("", selection: Binding(get: { at }, set: { n in withAnimation(.smooth(duration: 0.3)) { set(n) } })) { ForEach(all, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.segmented).labelsHidden() }
}

/// One of many: a tap shows them all.
struct PickRow: View {
    let icon: String, title: String, about: String, at: String, all: [(String, String)], set: (String) -> Void
    @Environment(\.look) private var p
    init(_ icon: String, _ title: String, _ about: String, _ at: String, _ all: [(String, String)], set: @escaping (String) -> Void) { self.icon = icon; self.title = title; self.about = about; self.at = at; self.all = all; self.set = set }
    var body: some View {
        Menu { Picker("", selection: Binding(get: { at }, set: set)) { ForEach(all, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.inline).labelsHidden() } label: {
            SetRow(icon, t(title), about.isEmpty ? "" : t(about)) { HStack(spacing: 5) { Text(all.first { $0.0 == at }?.1 ?? at).font(type(14, 600)).foregroundStyle(p.subtle).lineLimit(1); Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(p.faint) } }.multilineTextAlignment(.leading)
        }
        .buttonStyle(.press(0.985))
    }
}

/// Does something, or leads somewhere.
struct DoRow: View {
    let icon: String, title: String, about: String, button: String, act: () -> Void
    @Environment(\.look) private var p
    init(_ icon: String, _ title: String, _ about: String = "", button: String = "", act: @escaping () -> Void) { self.icon = icon; self.title = title; self.about = about; self.button = button; self.act = act }
    var body: some View {
        if button.isEmpty { Button(action: act) { SetRow(icon, t(title), about) { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.faint) }.multilineTextAlignment(.leading) }.buttonStyle(.press(0.985)) }
        else { SetRow(icon, t(title), about) { Pill(t(button), high: 36, size: 13.5, act: act) } }
    }
}

/// Does something that can't be undone: it asks first.
struct SureRow: View {
    let icon: String, title: String, about: String, button: String, asks: String, act: () -> Void
    @State private var asking = false
    init(_ icon: String, _ title: String, _ about: String, button: String, asks: String, act: @escaping () -> Void) { self.icon = icon; self.title = title; self.about = about; self.button = button; self.asks = asks; self.act = act }
    var body: some View {
        SetRow(icon, t(title), about) {
            Pill(t(button), high: 36, size: 13.5) { asking = true }.confirmationDialog(t(asks), isPresented: $asking, titleVisibility: .visible) { Button(t("Confirm"), role: .destructive, action: act); Button(t("Ignore"), role: .cancel) {} }
        }
    }
}

/// A line of words among the settings.
struct Words: View {
    let text: String
    @Environment(\.look) private var p
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(type(13.2)).lineSpacing(2.5).foregroundStyle(p.subtle).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.vertical, 13) }
}

/// Something that only counts while something else is on: it's pale, and can't be touched, otherwise.
extension View { func only(_ on: Bool) -> some View { opacity(on ? 1 : 0.4).disabled(!on).animation(.smooth(duration: 0.22), value: on) } }

/// Small things in lines, as many as fit into each.
struct Lines: Layout {
    var gap: CGFloat = 8
    private func put(_ wide: CGFloat, _ all: Subviews) -> ([CGPoint], CGSize) {
        var at: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, high: CGFloat = 0, most: CGFloat = 0
        for v in all { let s = v.sizeThatFits(.unspecified); if x > 0, x + s.width > wide { x = 0; y += high + gap; high = 0 }; at.append(CGPoint(x: x, y: y)); x += s.width + gap; high = max(high, s.height); most = max(most, x - gap) }
        return (at, CGSize(width: most, height: y + high))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { let s = put(proposal.width ?? .infinity, subviews).1; return CGSize(width: proposal.width ?? s.width, height: s.height) }
    func placeSubviews(in r: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { let (at, _) = put(r.width, subviews); for (i, v) in subviews.enumerated() { v.place(at: CGPoint(x: r.minX + at[i].x, y: r.minY + at[i].y), proposal: .unspecified) } }
}
