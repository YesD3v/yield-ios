// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

// How Yield looks, and the equalizer.

/// A small phone in the colors of a look and a theme.
private struct LookPreview: View {
    let half: Bool, light: Bool, main: RGB, second: RGB, picked: Bool
    var radius: CGFloat = 16
    @Environment(\.look) private var p
    var body: some View {
        Canvas { c, s in LookPreview.phone(c, s, half, light, main, second) }.clipShape(.rect(cornerRadius: radius, style: .continuous)).overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder((light ? Color.black : .white).opacity(0.14)) }
            .padding(3).overlay { RoundedRectangle(cornerRadius: radius + 3, style: .continuous).strokeBorder(p.accent, lineWidth: picked ? 2.4 : 0) }.animation(.smooth(duration: 0.25), value: picked)
    }

    private static func phone(_ c: GraphicsContext, _ s: CGSize, _ half: Bool, _ light: Bool, _ main: RGB, _ second: RGB) {
        let w = s.width, h = s.height, u = w / 100, accent = half ? accentFromChoice(main, light) : light ? RGB(0xFF17171B) : .white, ink = light ? RGB.black : .white, top = Settings.glassTop(main)
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path { Path(roundedRect: CGRect(x: x * u, y: y * u, width: w * u, height: h * u), cornerRadius: r * u, style: .continuous) }
        let all = Path(CGRect(origin: .zero, size: s))
        if half {
            c.fill(all, with: .color(Color(RGB(light ? 0xFFFBFBF9 : 0xFF0C0D0C))))
            c.fill(all, with: .linearGradient(Gradient(colors: [Color(accent.alpha(light ? 0.2 : 0.24)), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.7)))
        } else {
            c.fill(all, with: .linearGradient(Gradient(colors: light ? [Color(top.mix(.white, 0.58)), Color(second.mix(.white, 0.74))] : [Color(top.mix(main, 0.25)), Color(second)]), startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
        }
        // "My Mix", and the sound under it.
        c.fill(box(9, 14, 19, 6.5, 2), with: .color(Color(ink.alpha(0.92))))
        c.fill(box(31, 14, 23, 6.5, 2), with: .color(Color(accent)))
        c.fill(Path(ellipseIn: CGRect(x: 9 * u, y: 26.5 * u, width: 15 * u, height: 15 * u)), with: .color(Color(accent)))
        var wave = Path()
        for i in 0...40 { let q = CGPoint(x: (27 + CGFloat(i) * 1.65) * u, y: (34 + sin(CGFloat(i) * 0.62) * 5.2 * (1 - CGFloat(i) / 44)) * u); if i == 0 { wave.move(to: q) } else { wave.addLine(to: q) } }
        c.stroke(wave, with: .linearGradient(Gradient(colors: [Color(accent), Color(accent.alpha(0.1))]), startPoint: CGPoint(x: 27 * u, y: 0), endPoint: CGPoint(x: 94 * u, y: 0)), style: StrokeStyle(lineWidth: 1.7 * u, lineCap: .round))
        for n in 0..<3 {
            let x = 9 + CGFloat(n) * 33, tile = box(x, 50, 29, 29, 6)
            if half {
                c.fill(tile, with: .color(Color(accent.alpha(0.13))))
                for i in 0..<6 { for j in 0..<6 { let r = (0.35 + 0.65 * abs(sin((Double(i) * 1.7 + Double(j) * (1.1 + Double(n))) * 0.8))) * 1.7 * u; c.fill(Path(ellipseIn: CGRect(x: (x + (CGFloat(i) + 0.5) * 29 / 6) * u - r, y: (50 + (CGFloat(j) + 0.5) * 29 / 6) * u - r, width: 2 * r, height: 2 * r)), with: .color(Color(accent.alpha(0.85)))) } }
            } else {
                c.fill(tile, with: .linearGradient(Gradient(colors: [.white.opacity(light ? 0.8 : 0.26), .white.opacity(light ? 0.45 : 0.1)]), startPoint: CGPoint(x: 0, y: 50 * u), endPoint: CGPoint(x: 0, y: 79 * u)))
                c.stroke(tile, with: .color(.white.opacity(0.3)), lineWidth: 0.7 * u)
            }
        }
        var y: CGFloat = 87
        while y * u < h - 30 * u { c.fill(box(9, y, 10, 10, 2.5), with: .color(Color(ink.alpha(0.16)))); c.fill(box(23, y + 1.6, 38, 2.8, 1.4), with: .color(Color(ink.alpha(0.62)))); c.fill(box(23, y + 6, 25, 2.4, 1.2), with: .color(Color(ink.alpha(0.28)))); y += 14 }
        // The bar at the bottom, and the search next to it.
        let t = h / u - 21
        for b in [box(7, t, 66, 15, 7.5), box(77, t, 15, 15, 7.5)] {
            c.fill(b, with: half ? .color(Color(light ? RGB(0xFFF1F2EE) : RGB(0xFF0B0B0D).mix(accent, 0.05))) : .linearGradient(Gradient(colors: [.white.opacity(light ? 0.75 : 0.32), .white.opacity(light ? 0.5 : 0.14)]), startPoint: CGPoint(x: 0, y: t * u), endPoint: CGPoint(x: 0, y: h)))
            c.stroke(b, with: .color(half ? Color(ink.alpha(0.12)) : .white.opacity(0.35)), lineWidth: 0.8 * u)
        }
        for i in 0..<3 { c.fill(box(16 + CGFloat(i) * 21, t + 4.7, 5.6, 5.6, 1.8), with: .color(i == 0 ? Color(accent) : Color(ink.alpha(0.4)))) }
        c.stroke(Path(ellipseIn: CGRect(x: 82 * u, y: (t + 4.7) * u, width: 4.6 * u, height: 4.6 * u)), with: .color(Color(ink.alpha(0.5))), lineWidth: 1.2 * u)
    }
}

struct AppearancePage: View {
    @Environment(\.look) private var p
    var body: some View {
        let s = app.set, light = p.light, m = app.mood, dynamic = m.map { (accentFromCover($0.main, false), $0.b) } ?? (RGB(0xFFB9A8FF), RGB(0xFF16122A))
        let all: [(ColorTheme?, RGB, RGB)] = [(nil, dynamic.0, dynamic.1)] + (ColorTheme.all + s.ownThemes).map { th -> (ColorTheme?, RGB, RGB) in (th, RGB(th.main) ?? .white, RGB(th.second) ?? .black) }
        let at = s.lookColorMode != "theme" && s.backdropMode != "color" ? 0 : all.firstIndex { $0.0 != nil && $0.0?.id == s.themeId } ?? 0
        VStack(spacing: 0) {
            // The one big choice.
            HStack(spacing: 14) {
                ForEach([("glass", "Liquid glass"), ("halftone", "Halftone")], id: \.0) { k, n in
                    Button { withAnimation(.smooth(duration: 0.4)) { app.change { $0.look = k } } } label: { VStack(spacing: 10) { LookPreview(half: k == "halftone", light: light, main: all[at].1, second: all[at].2, picked: s.look == k, radius: 26).aspectRatio(0.56, contentMode: .fit); Text(t(n)).font(type(15, 700)).foregroundStyle(s.look == k ? p.accent : p.subtle) } }.buttonStyle(.press(0.96)).accessibilityAddTraits(s.look == k ? .isSelected : [])
                }
            }
            .padding(.horizontal, 24).padding(.top, 16)
            Board("Color theme") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 14) {
                    ForEach(Array(all.enumerated()), id: \.offset) { i, th in
                        let own = th.0?.isOwn == true, name = th.0.map { $0.isOwn ? $0.name : t($0.name) } ?? t("Dynamic")
                        Button { if i == at, own { app.sheet = .theme(th.0) } else { withAnimation(.smooth(duration: 0.4)) { app.change { $0 = $0.themed(th.0) } } } } label: { VStack(spacing: 5) { LookPreview(half: s.halftone, light: light, main: th.1, second: th.2, picked: i == at).frame(height: 118); HStack(spacing: 3) { Text(name).font(type(12.5, 600)).lineLimit(1).minimumScaleFactor(0.8); if own, i == at { Image(systemName: "pencil").font(.system(size: 9, weight: .bold)) } }.foregroundStyle(i == at ? p.accent : p.text) } }
                            .buttonStyle(.press(0.94)).contextMenu { if own { Button { app.sheet = .theme(th.0) } label: { Label(t("Edit"), systemImage: "pencil") } } }
                    }
                    // The last one makes a new theme, starting from the one in use.
                    Button { app.sheet = .theme(ColorTheme(id: "", name: "", main: all[at].1.text, second: all[at].2.text, isOwn: false)) } label: { VStack(spacing: 5) { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(p.text.opacity(0.05)).strokeBorder(p.text.opacity(0.2), lineWidth: 1.2).overlay { Image(systemName: "plus").font(.system(size: 22, weight: .semibold)).foregroundStyle(p.text) }.padding(3).frame(height: 118); Text(t("New theme")).font(type(12.5, 600)).foregroundStyle(p.text).lineLimit(1).minimumScaleFactor(0.8) } }.buttonStyle(.press(0.94))
                }
                .padding(14)
            }
            if !s.halftone {
                Board("Background") {
                    if s.backdropMode != "color" { SlideRow("paintpalette", "Tint", "How strongly the cover's own colors tint it", s.backdropTint, 0...100, 1) { "\(Int($0))%" } set: { v in app.change { $0.backdropTint = v } } }
                    SlideRow("sun.max", "Brightness", "Darker is easier to read; brighter shows more of the cover", s.backdropBrightness, 0...100, 1) { "\(Int($0))%" } set: { v in app.change { $0.backdropBrightness = v } }
                    SwitchRow("circle.hexagongrid", "Motion", "The background drifts slowly, like it's alive", s.backdropMotion) { v in app.change { $0.backdropMotion = v } }.only(s.backdropMode != "color")
                    SetRow("arrow.uturn.backward", t("Reset to default"), t("Restores the original settings of this section")) { Pill(t("Reset"), high: 36, size: 13.5) { app.change { $0.backdropTint = 50; $0.backdropBrightness = 50; $0.backdropMotion = true } } }.only(s.backdropTint != 50 || s.backdropBrightness != 50 || !s.backdropMotion)
                }
            }
            Board {
                ChoiceRow("sun.max", "Dark or light", "The player stays dark", s.lightMode, [("dark", "Dark"), ("light", "Light"), ("windows", "System")]) { v in app.change { $0.lightMode = v } }
                ChoiceRow("waveform", "Visualizer on Home", "Moves with what plays, in your color", s.homeVisual, [("wave", "Waves"), ("bars", "Bars"), ("dots", "Dots")]) { v in app.change { $0.homeVisual = v } }
                ChoiceRow("play.circle", "Play button", s.playLook == "auto" ? "Automatic has a circle on Halftone, and none on Liquid Glass" : "", s.playLook, [("auto", "Automatic"), ("circle", "Circle"), ("plain", "No circle")]) { v in app.change { $0.playLook = v } }
                ChoiceRow("speaker.wave.2", "Playing indicator", "In lists and in the queue", s.playingMark, [("wave", "Waveform"), ("bars", "Bars"), ("speaker", "Speaker")]) { v in app.change { $0.playingMark = v } }
                DoRow("ellipsis.rectangle", "Buttons in the player", t("Which ones are in the bar at the bottom, and in which order"), button: "Edit") { app.sheet = .buttons }
                SlideRow("photo", "Cover in the player", "How much of the room it takes", s.coverSize, 50...100, 5) { "\(Int($0))%" } set: { v in app.change { $0.coverSize = v } }
            }
            Board {
                PickRow("globe", "Language", "", s.language, [("windows", t("Same as the system"))] + Lang.all) { v in app.change { $0.language = v } }
                PickRow("arrow.up.arrow.down", "Order in the Library", "", s.libraryOrder, [("added", t("Newest first")), ("az", t("A to Z")), ("own", t("Your order"))]) { v in app.change { $0.libraryOrder = v } }
            }
        }
    }
}

/// The sheet a theme is made in: its name, and two colors.
struct ThemeSheet: View {
    let old: ColorTheme?
    @State private var name: String
    @State private var main: Color
    @State private var second: Color
    @State private var asking = false
    @Environment(\.look) private var p
    init(old: ColorTheme?) { self.old = old; _name = State(initialValue: old?.name ?? ""); _main = State(initialValue: Color(old.flatMap { RGB($0.main) } ?? .white)); _second = State(initialValue: Color(old.flatMap { RGB($0.second) } ?? .black)) }

    private func plain(_ c: Color) -> RGB { let r = c.resolve(in: EnvironmentValues()); return RGB(r.red.clamped(0, 1), r.green.clamped(0, 1), r.blue.clamped(0, 1)) }
    private func save() {
        let th = ColorTheme(id: old?.id.some ?? "own-\(String(Int(Date().timeIntervalSince1970 * 1000), radix: 16))", name: name.trimmed.some ?? t("My theme"), main: plain(main).text, second: plain(second).text, isOwn: true)
        app.change { if let i = $0.ownThemes.firstIndex(where: { $0.id == th.id }) { $0.ownThemes[i] = th } else { $0.ownThemes.append(th) }; $0 = $0.themed(th) }
        app.sheet = nil
    }
    var body: some View {
        let mine = old?.isOwn == true
        Drawer(t(mine ? "Edit this theme" : "New theme"), done: save) {
            HStack(spacing: 14) { ForEach([false, true], id: \.self) { LookPreview(half: $0, light: false, main: plain(main), second: plain(second), picked: false, radius: 22).aspectRatio(0.62, contentMode: .fit) } }.padding(.horizontal, 44).padding(.top, 14)
            TextField(t("Name"), text: $name).font(type(17, 600)).multilineTextAlignment(.center).frame(height: 50).plate(.capsule, p).padding(.horizontal, 20).padding(.top, 18)
            Board {
                ColorPicker(selection: $main, supportsOpacity: false) { Text(t("Main color")).font(type(15.5, 600)).foregroundStyle(p.text) }.padding(.horizontal, 17).padding(.vertical, 13)
                ColorPicker(selection: $second, supportsOpacity: false) { Text(t("Second color")).font(type(15.5, 600)).foregroundStyle(p.text) }.padding(.horizontal, 17).padding(.vertical, 13)
            }
            if mine, let old {
                Pill(t("Delete this theme"), "trash", high: 42, size: 14) { asking = true }.padding(.top, 20).confirmationDialog(t("Delete it?"), isPresented: $asking, titleVisibility: .visible) {
                    Button(t("Confirm"), role: .destructive) { app.change { let used = $0.themeId == old.id; $0.ownThemes.removeAll { $0.id == old.id }; if used { $0 = $0.themed(nil) } }; app.sheet = nil }
                    Button(t("Ignore"), role: .cancel) {}
                }
            }
        }
    }
}

// MARK: - the equalizer

struct EqualizerBoard: View {
    @State private var name = ""
    @State private var asking = false
    @Environment(\.look) private var p
    var body: some View {
        let s = deck.soundNow, gains = s.eqGains, own = app.set.eqOwn
        let same = { (c: [Double]) in zip(gains, c).allSatisfy { abs($0 - $1) < 0.26 } }
        let mine = own.first { same($0.gains) }, ready = EqCurve.all.first { same($0.gains) }.map { t($0.name) } ?? mine?.name
        Board {
            SwitchRow("slider.vertical.3", "Equalizer", s.eqEnabled ? tf("{0}: drag a band up or down, tap it twice to set it back to 0", ready ?? t("Your own")) : "Off: songs sound as they were made", s.eqEnabled) { v in deck.change { $0.eqEnabled = v } }
            Curve(gains: gains, on: s.eqEnabled) { i, db in deck.change { $0.eqGains[i] = db; $0.eqEnabled = true } }.frame(height: 236).padding(.horizontal, 16).padding(.vertical, 14)
            Lines { ForEach(Array((EqCurve.all.map { EqCurve(name: t($0.name), gains: $0.gains) } + own).enumerated()), id: \.offset) { _, c in Chip(c.name, on: same(c.gains)) { withAnimation(.spring(duration: 0.45, bounce: 0.2)) { deck.change { $0.eqGains = c.gains; $0.eqEnabled = true } } } } }.padding(14)
            if let mine {
                Pill(t("Delete this curve"), "trash", high: 40, size: 14) { asking = true }.padding(14).frame(maxWidth: .infinity, alignment: .leading).confirmationDialog(t("Delete it?"), isPresented: $asking, titleVisibility: .visible) { Button(t("Confirm"), role: .destructive) { app.change { $0.eqOwn.removeAll { $0 == mine } } }; Button(t("Ignore"), role: .cancel) {} }
            } else if ready == nil {
                HStack(spacing: 9) { TextField(t("Name"), text: $name).font(type(14.5)).padding(.horizontal, 16).frame(height: 42).background(p.raised, in: .capsule); Pill(t("Save this curve"), "plus", high: 42, size: 14) { app.change { $0.eqOwn.append(EqCurve(name: String(name.trimmed.prefix(24)), gains: gains)) }; name = "" }.only(!name.isBlank) }.padding(14)
            }
        }
    }
}

/// The curve, with a handle on every band.
private struct Curve: View {
    let gains: [Double], on: Bool, put: (Int, Double) -> Void
    @State private var held = -1
    @State private var start = 0.0
    @Environment(\.look) private var p
    var body: some View {
        GeometryReader { g in
            Drawn(g: Five(gains), lit: on ? 1 : 0, held: held, p: p).animation(.spring(duration: 0.35, bounce: 0.2), value: gains).animation(.smooth(duration: 0.26), value: on)
                .contentShape(.rect)
                .gesture(SpatialTapGesture(count: 2).onEnded { put(Int($0.location.x / g.size.width * 5).clamped(0, 4), 0) })
                .gesture(DragGesture(minimumDistance: 5).onChanged { d in
                    if held < 0 { held = Int(d.startLocation.x / g.size.width * 5).clamped(0, 4); start = gains[held] }
                    let db = (start - Double(d.translation.height / (g.size.height - 74)) * 24).clamped(-12, 12).rounded()
                    if db != gains[held] { put(held, db) }
                }.onEnded { _ in held = -1 })
        }
        .sensoryFeedback(.selection, trigger: gains).accessibilityLabel(t("Equalizer"))
    }

    /// The five bands, so the curve can glide from one shape to another.
    struct Five: VectorArithmetic {
        var a: SIMD8<Double>
        init(_ g: [Double]) { a = .zero; for i in 0..<min(g.count, 5) { a[i] = g[i] } }
        static var zero: Five { Five([]) }
        static func + (x: Five, y: Five) -> Five { var o = x; o.a += y.a; return o }
        static func - (x: Five, y: Five) -> Five { var o = x; o.a -= y.a; return o }
        mutating func scale(by k: Double) { a *= k }
        var magnitudeSquared: Double { (a * a).sum() }
        var list: [Double] { (0..<5).map { a[$0] } }
    }
    private struct Drawn: View, Animatable {
        var g: Five, lit: Double
        let held: Int, p: Palette
        var animatableData: AnimatablePair<Five, Double> { get { .init(g, lit) } set { g = newValue.first; lit = newValue.second } }
        var body: some View {
            Canvas { c, s in
                let top: CGFloat = 28, high = s.height - 74, list = g.list
                func x(_ i: Int) -> CGFloat { s.width * (CGFloat(i) + 0.5) / 5 }
                func y(_ db: Double) -> CGFloat { top + high / 2 - CGFloat(db) / 12 * high / 2 }
                for v in [12.0, 0, -12] { c.fill(Path(CGRect(x: 0, y: y(v), width: s.width, height: 0.8)), with: .color(p.divider)) }
                for i in 0..<5 { c.fill(Path(CGRect(x: x(i), y: top, width: 0.8, height: high)), with: .color(p.divider)) }
                // What it really does to the sound, from the lows to the highs.
                var line = Path()
                for k in 0...90 { let u = Double(k) / 90, hz = 24 * pow(16000.0 / 24, -0.03 + 1.09 * u), q = CGPoint(x: CGFloat(u) * s.width, y: y(eqResponse(list, hz).clamped(-14, 14))); if k == 0 { line.move(to: q) } else { line.addLine(to: q) } }
                let ink = p.accent.opacity(0.35 + 0.65 * lit)
                var under = line
                under.addLine(to: CGPoint(x: s.width, y: y(0))); under.addLine(to: CGPoint(x: 0, y: y(0))); under.closeSubpath()
                c.fill(under, with: .color(ink.opacity(0.18)))
                c.stroke(line, with: .color(ink), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                for i in 0..<5 {
                    let at = CGPoint(x: x(i), y: y(list[i])), r: CGFloat = held == i ? 11 : 9
                    c.fill(Path(ellipseIn: CGRect(x: at.x - r - 3, y: at.y - r - 3, width: 2 * r + 6, height: 2 * r + 6)), with: .color(p.floor))
                    c.fill(Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: 2 * r, height: 2 * r)), with: .color(p.accent.opacity(0.45 + 0.55 * lit)))
                    c.draw(Text(["60", "230", "910", "3.6k", "14k"][i]).font(type(12, 600)).foregroundStyle(p.subtle), at: CGPoint(x: x(i), y: s.height - 18))
                    let db = Int(list[i].rounded())
                    if db != 0 { c.draw(Text(db > 0 ? "+\(db)" : "\(db)").font(type(12.5, 700)).foregroundStyle(p.text), at: CGPoint(x: x(i), y: at.y - 24)) }
                }
            }
        }
    }
}
