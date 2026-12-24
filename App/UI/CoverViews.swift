// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

/// A cover. Until it's there, a quiet note stands in for it, or what was there before; the new one comes in over that.
struct Cover: View {
    let url: String?
    /// About how large it's loaded, in points of the screen itself.
    var px = 400
    /// Its name on it, for the ones Yield draws for playlists.
    var words = true
    /// A smaller one of the same that's probably loaded already.
    var under = 0
    @State private var had: (key: String, image: UIImage)? = nil
    @Environment(\.look) private var p

    var body: some View {
        let from = url.map(app.picture) ?? "", key = "\(px) \(from)"
        let ready = from.isEmpty ? nil : Pictures.shared.ready(from, px) ?? (under > 0 ? Pictures.shared.ready(from, under) : nil)
        ZStack {
            if had == nil, ready == nil {
                LinearGradient(colors: [p.text.opacity(0.13), p.text.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing)
                GeometryReader { g in Image(systemName: "music.note").font(.system(size: g.size.width * 0.36, weight: .semibold)).foregroundStyle(p.text.opacity(0.3)).frame(width: g.size.width, height: g.size.height) }
            }
            if let m = had?.key == key ? had?.image : ready ?? had?.image {
                Color.clear.overlay { Image(uiImage: m).resizable().aspectRatio(contentMode: .fill) }.clipped().id(had?.key == key || ready == nil ? had?.key ?? key : key)
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.linear(duration: 0.05).delay(0.25))))
            }
            if words, let url, url.hasPrefix("wave:"), app.set.listNames, let n = Presets.parts(url)?.name, !n.isBlank { CoverLetters(text: n, own: true) }
        }
        .clipped()
        .task(id: key) {
            if from.isEmpty { had = nil; return }
            if let m = Pictures.shared.ready(from, px) { had = (key, m); return }
            let m = await Pictures.shared.get(from, px)
            if Task.isCancelled { return }
            if let m { withAnimation(.easeOut(duration: 0.25)) { had = (key, m) } } else { had = nil }
        }
        .accessibilityHidden(true)
    }
}

struct SongCover: View {
    let song: Track
    var px = 160
    var under = 0
    var body: some View { Cover(url: app.coverOf(song), px: px, under: under) }
}

/// Liked Songs, downloads: a sign on the look's own colors.
struct SignCover: View {
    let icon: String
    @Environment(\.look) private var p
    var body: some View {
        LinearGradient(colors: p.liked, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay { GeometryReader { g in Image(systemName: icon).font(.system(size: g.size.width * 0.34, weight: .bold)).foregroundStyle(.white).shadow(color: .black.opacity(0.2), radius: g.size.width * 0.03, y: g.size.width * 0.015).frame(width: g.size.width, height: g.size.height) } }
    }
}

/// How wide words are in the covers' letters, for letters a hundred high.
@MainActor private enum Wide {
    private static var made: [String: CGFloat] = [:]
    static func of(_ s: String, _ stretch: CGFloat) -> CGFloat {
        let k = "\(stretch) \(s)"
        if let w = made[k] { return w }
        let a = NSAttributedString(string: s, attributes: [.init(kCTFontAttributeName as String): Letters.face(100, 800, wide: stretch, big: true)])
        let w = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(a), nil, nil, nil)
        if made.count > 400 { made = [:] }
        made[k] = w
        return w
    }
    private static var broken: [String: [String]] = [:]
    static func lines(_ text: String, _ make: () -> [String]) -> [String] { if let l = broken[text] { return l }; let l = make(); broken[text] = l; return l }
}

/// A mix's name on its cover, with the mark over it. "MIX|1" has a part on the left and one on the right. `own`: a playlist's name, which is broken into lines first.
struct CoverLetters: View {
    let text: String
    var own = false

    private static func most(_ n: Int) -> CGFloat { n == 1 ? 115 : n == 2 ? 96 : 78 }
    var body: some View {
        let lines = own ? Wide.lines(text) { Covers.breakLines(text, 3) { l in Double(min(100 * 414 / max(l.map { Wide.of($0, 1.3) }.max() ?? 1, 1), Self.most(l.count))) } } : text.cut("\n")
        let wide = max(lines.map { Wide.of(own ? $0 : $0.replacingOccurrences(of: "|", with: "  "), 1.3) }.max() ?? 1, 1), size = min(Self.most(lines.count), 100 * 414 / wide)
        // On a picture that's shown in full, which can be bright right there, there's a little shade under them.
        let shade = !own && !app.set.mixDots
        Canvas(rendersAsynchronously: false) { c, s in
            let k = s.width / 480
            if shade { c.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(Gradient(stops: [.init(color: .black.opacity(0.26), location: 0), .init(color: .clear, location: 0.3), .init(color: .clear, location: 0.42), .init(color: .black.opacity(0.62), location: 1)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: s.height))) }
            c.fill(Emblem.mark.path(in: CGRect(x: 31 * k, y: 31 * k, width: 58 * k, height: 53 * k)), with: .color(.white))
            let font = Font(Letters.face(size * k, 800, wide: 1.3, big: true))
            for (n, l) in lines.reversed().enumerated() {
                let parts = own ? [l] : l.cut("|"), base = 445 * k - CGFloat(n) * size * 0.72 * 1.24 * k
                func put(_ s: String, right: Bool) {
                    let r = c.resolve(Text(s).font(font).foregroundStyle(.white)), room = CGSize(width: 2000, height: 500), w = r.measure(in: room)
                    c.draw(r, at: CGPoint(x: right ? 449 * k - w.width : 31 * k, y: base - r.firstBaseline(in: room)), anchor: .topLeading)
                }
                put(parts[0], right: false)
                if let b = parts[safe: 1], !b.isEmpty { put(b, right: true) }
            }
        }
        .allowsHitTesting(false)
    }
}

/// A genre's name in big letters on its card.
struct CardLetters: View {
    let title: String
    var body: some View {
        let fits = { (l: [String]) -> CGFloat in min(100 * 460 / max(l.map { Wide.of($0, 1.22) }.max() ?? 1, 1), 60) }
        let lines = Wide.lines("card:\(title)") { Covers.breakLines(title, 3) { Double(fits($0)) } }, size = fits(lines)
        Canvas { c, s in
            let k = s.width / 528, font = Font(Letters.face(size * k, 800, wide: 1.22, big: true))
            for (n, l) in lines.reversed().enumerated() {
                let r = c.resolve(Text(l).font(font).foregroundStyle(.white)), room = CGSize(width: 2000, height: 500)
                c.draw(r, at: CGPoint(x: 34 * k, y: s.height - 34 * k - CGFloat(n) * size * 0.98 * k - r.firstBaseline(in: room)), anchor: .topLeading)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The logo of the service something came from, in the corner of its cover.
struct ServiceCorner: View {
    let service: Service, size: CGFloat
    var body: some View {
        Emblem.of(service, small: true).fill(.white.opacity(0.92)).frame(width: size, height: size).padding(size * 0.45)
            .background { RadialGradient(colors: [.black.opacity(0.5), .clear], center: .center, startRadius: 0, endRadius: size * 1.5).scaleEffect(1.6) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).allowsHitTesting(false)
    }
}

/// The cover of something in the library.
struct LibCover: View {
    let item: LibItem
    var px = 400
    var body: some View {
        if let i = item.icon { SignCover(icon: i) } else {
            Cover(url: item.group == 3 ? app.face(item.title) : item.image, px: px).overlay { if let s = item.from, app.set.serviceCorner { ServiceCorner(service: s, size: px > 200 ? 22 : 13) } }.clipped()
        }
    }
}

/// A tile's picture with everything that belongs on it.
struct TileCover: View {
    let tile: Tile
    var px = 440
    var body: some View {
        Cover(url: tile.kind == .track ? tile.song.flatMap(app.coverOf) ?? tile.image : tile.image, px: px).overlay {
            if tile.kind == .mix, app.set.mixNames { CoverLetters(text: tile.coverText) }
            if tile.kind == .category, app.set.genreNames { CardLetters(title: tile.title) }
        }
    }
}
extension Tile { var isRound: Bool { kind == .artist || kind == .spotArtist } }
