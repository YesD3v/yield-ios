// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

extension Color { init(_ c: RGB) { self.init(.sRGB, red: Double(c.r), green: Double(c.g), blue: Double(c.b), opacity: Double(c.a)) } }

/// The two looks, each dark or light. Liquid glass: the phone's own glass over the cover's colors. Halftone: flat, with one accent color.
struct Palette: Equatable {
    var glass = true, light = false
    /// It's on a plate of glass already: glass on glass would only be grey.
    var flat = false
    var accent = Color.white, onAccent = Color(RGB(0xFF0A0A0C)), text = Color.white, subtle = Color.white, faint = Color.white, ghost = Color.white
    var window = Color.black, raised = Color.white, selected = Color.white, chip = Color.white, divider = Color.white, rail = Color.white, card = Color.white, group = Color.white, floor = Color.black
    var warn = Color.orange, error = Color.red
    /// The accent as numbers, for what's drawn by hand.
    var ink = RGB.white

    static func of(halftone: Bool, light: Bool, _ chosen: RGB) -> Palette {
        func pick(_ glassDark: UInt32, _ glassLight: UInt32, _ flatDark: UInt32, _ flatLight: UInt32) -> Color { Color(RGB(halftone ? light ? flatLight : flatDark : light ? glassLight : glassDark)) }
        let accent = halftone ? chosen : light ? RGB(0xFF17171B) : .white
        return Palette(glass: !halftone, light: light, accent: Color(accent), onAccent: pick(0xFF0A0A0C, 0xFFFFFFFF, 0xFF0A0A0C, 0xFFFFFFFF), text: pick(0xFFF2F2F5, 0xFF17171B, 0xFFF2F2F5, 0xFF171816), subtle: pick(0xB3FFFFFF, 0xA6000000, 0x9EFFFFFF, 0x9E000000),
            faint: pick(0x80FFFFFF, 0x78000000, 0x70FFFFFF, 0x75000000), ghost: pick(0x1FFFFFFF, 0x17000000, 0x12FFFFFF, 0x12000000), window: pick(0xFF0A0A0C, 0xFFF1F1F4, 0xFF070807, 0xFFEDEEEA), raised: pick(0x17FFFFFF, 0x14000000, 0x17FFFFFF, 0x12000000),
            selected: halftone ? Color(accent.alpha(light ? 0.15 : 0.19)) : pick(0x38FFFFFF, 0x24000000, 0, 0), chip: pick(0x17FFFFFF, 0x80FFFFFF, 0x1AFFFFFF, 0x10000000), divider: pick(0x1AFFFFFF, 0x17000000, 0x14FFFFFF, 0x14000000),
            rail: pick(0x3AFFFFFF, 0x2E000000, 0x5AFFFFFF, 0x2B000000), card: pick(0x17FFFFFF, 0x8CFFFFFF, 0xFF1C1D1C, 0xFFFFFFFF), group: pick(0x17FFFFFF, 0x66FFFFFF, 0xFF131413, 0xFFFFFFFF), floor: pick(0xFF131317, 0xFFF6F6F9, 0xFF131317, 0xFFF4F5F2),
            warn: pick(0xFFFFC46B, 0xFF9C5B00, 0xFFFFC46B, 0xFF9C5B00), error: pick(0xFFFF9A8A, 0xFFC5221F, 0xFFFF9A8A, 0xFFC5221F), ink: accent)
    }
    var onPlate: Palette { var p = self; p.flat = true; return p }
    /// Liked Songs' tile.
    var liked: [Color] {
        if glass { return light ? [Color(RGB(0xFF8A8A96)), Color(RGB(0xFF4A4A55))] : [Color(RGB(0x99FFFFFF)), Color(RGB(0x2BFFFFFF))] }
        return light ? [Color(ink.mix(.white, 0.3)), Color(ink.mix(.black, 0.25))] : [Color(ink.mix(.black, 0.25)), Color(ink.mix(.black, 0.8))]
    }
}

extension EnvironmentValues {
    /// The colors of what it's in: the player is always dark.
    @Entry var look = Palette()
    /// Where covers fly from and to.
    @Entry var flight: Namespace.ID?
}

/// The colors as they are now. The accent glides from one cover's to the next.
@MainActor let theme = Theme()
@MainActor @Observable final class Theme {
    private(set) var bright = Palette.of(halftone: false, light: false, .white)
    /// The player is always dark.
    private(set) var dark = Palette.of(halftone: false, light: false, .white)
    /// What's switched on: the cover's color, strong enough for the white knob. (It changes with every cover, so it isn't one of the colors
    /// everything in the app looks at: all of it would be drawn anew then, just when a page opens.)
    private(set) var lit = Color.gray
    @ObservationIgnored private var isSet = false

    func follow(_ system: ColorScheme) {
        let s = app.set, light = s.lightMode == "light" || s.lightMode == "windows" && system == .light, main = app.mood?.main
        func accent(_ light: Bool) -> RGB { s.lookColorMode == "theme" ? accentFromChoice(RGB(s.lookColor) ?? RGB(0xFFDFF5CB), light) : accentFromCover(main, light) }
        let (hue, much, _) = hslOf(accent(light)), on = Color(much < 0.12 ? RGB(light ? 0xFF6A6A74 : 0xFF8A8A96) : hsl(hue, (much * 1.1).clamped(0.45, 0.8), light ? 0.48 : 0.57))
        if on != lit { lit = on }
        let a = Palette.of(halftone: s.halftone, light: light, accent(light)), b = Palette.of(halftone: s.halftone, light: false, accent(false))
        if a == bright, b == dark { return }
        withAnimation(isSet ? .smooth(duration: 0.45) : nil) { bright = a; dark = b }
        isSet = true
    }
}

// MARK: - letters

/// The same letters as on the desktop, wider for headings, and as large as the phone's text size says.
enum Letters {
    nonisolated(unsafe) static var scale: CGFloat = 1
    private static let file: CTFontDescriptor? = Bundle.main.url(forResource: "inter", withExtension: "ttf").flatMap { CTFontManagerCreateFontDescriptorsFromURL($0 as CFURL) as? [CTFontDescriptor] }?.first
    private struct Key: Hashable { let size: CGFloat, weight: Int, wide: CGFloat, big: Bool }
    private static let made = Guarded<[Key: CTFont]>([:])

    static func face(_ size: CGFloat, _ weight: Int = 500, wide: CGFloat = 1, big: Bool = false) -> CTFont {
        made.with { m in
            let k = Key(size: size, weight: weight, wide: wide, big: big)
            if let f = m[k] { return f }
            // "wght" and "opsz": how heavy, and drawn for which size.
            let axes = [0x77676874: weight == 600 ? 560 : weight, 0x6F70737A: Int(big ? 32 : min(max(size, 14), 32))]
            var matrix = CGAffineTransform(scaleX: wide, y: 1)
            let f: CTFont
            if let file {
                let d = CTFontDescriptorCreateCopyWithAttributes(file, [kCTFontVariationAttribute: axes] as CFDictionary)
                f = wide == 1 ? CTFontCreateWithFontDescriptor(d, size, nil) : CTFontCreateWithFontDescriptor(d, size, &matrix)
            }
            else { f = UIFont.systemFont(ofSize: size, weight: weight >= 800 ? .heavy : weight >= 700 ? .bold : weight >= 600 ? .semibold : .medium) as CTFont }
            if m.count > 200 { m = [:] }
            m[k] = f
            return f
        }
    }
}
func type(_ size: CGFloat, _ weight: Int = 500, wide: CGFloat = 1) -> Font { Font(Letters.face((size * Letters.scale * 2).rounded() / 2, weight, wide: wide, big: wide > 1)) }
func heading(_ size: CGFloat) -> Font { type(size, 700, wide: 1.16) }

// MARK: - glass

extension View {
    /// A plate things stand on: real glass, or flat in Halftone.
    @ViewBuilder func plate<S: InsettableShape>(_ shape: S, _ p: Palette, tint: Color? = nil, touch: Bool = false, clear: Bool = false) -> some View {
        if p.glass, !p.flat, !without("glass") { glassEffect((clear ? Glass.clear : .regular).tint(tint).interactive(touch), in: shape) } else { background(tint ?? (p.glass ? p.card : p.group), in: shape) }
    }
    /// A large plate that's part of the page and scrolls with it. It looks like glass, but it's a color with light on its edge: what's behind it is
    /// soft by itself, and real glass of that size has to be worked out anew for every picture while it moves. The buttons that float are real.
    @ViewBuilder func slab(_ radius: CGFloat, _ p: Palette) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if p.glass, !p.flat {
            background(p.light ? Color.white.opacity(0.52) : Color.black.opacity(0.27), in: shape)
                .overlay { shape.strokeBorder(LinearGradient(colors: p.light ? [.white.opacity(0.95), .white.opacity(0.35), .white.opacity(0.7)] : [.white.opacity(0.24), .white.opacity(0.05), .white.opacity(0.13)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8).allowsHitTesting(false) }
        } else { plate(shape, p) }
    }
}
/// It gives in a little while it's held: for everything that isn't made of glass.
struct Press: ButtonStyle {
    var give = 0.97
    /// The finger is down: it's about to be tapped.
    var down: (() -> Void)?
    func makeBody(configuration c: Configuration) -> some View {
        c.label.contentShape(.rect).scaleEffect(c.isPressed ? give : 1).opacity(c.isPressed ? 0.85 : 1).animation(.spring(duration: 0.28, bounce: 0.3), value: c.isPressed).onChange(of: c.isPressed) { if $1 { down?() } }
    }
}
extension ButtonStyle where Self == Press {
    static var press: Press { Press() }
    static func press(_ give: Double, down: (() -> Void)? = nil) -> Press { Press(give: give, down: down) }
}
