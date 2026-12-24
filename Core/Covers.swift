// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
import CoreText
import ImageIO
#endif

/// The covers Yield draws itself: mixes and YouTube's own playlists as dots in one color, and the cards of moods and genres with a picture of
/// each. Only the picture is made here; the mark and the letters go over it when it's drawn, so they're always sharp.
///
/// They have addresses of their own: "dots:210|https://…" (a mix: a picture as dots in that hue; -1 is grey), "genre:Chill", and "list:id" or
/// "chart:id" for YouTube's own playlists.
enum Covers {
    /// Dots per side of a cover.
    private static let DOTS = 36
    private static let COLUMNS = 48, ROWS = 30
    /// How much finer a genre's picture is drawn than its dots.
    private static let FINE = 8

    /// The font with the genres' pictures.
    static var pictures: Data?

    static func isDrawn(_ url: String) -> Bool { ["dots:", "genre:", "list:", "chart:", "wave:"].contains { url.hasPrefix($0) } }

    // MARK: - pictures from elsewhere

    private static func place(_ url: String) -> URL { Store.local.appendingPathComponent("covers").appendingPathComponent(shortName(url)) }

    /// A picture as it came, kept on disk.
    static func bytes(_ url: String) async -> Data? {
        if url.isEmpty { return nil }
        if !url.hasPrefix("http") { return try? Data(contentsOf: Local.file(url)) }
        let f = place(url)
        if let d = try? Data(contentsOf: f) { return d }
        guard let d = try? await Net.bytes(url), d.count > 100 else { return nil }
        try? FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: f, options: .atomic)
        return d
    }
    static func kept(_ url: String) -> Data? { url.hasPrefix("http") ? try? Data(contentsOf: place(url)) : try? Data(contentsOf: Local.file(url)) }
    static func size() -> Int { folderSize(Store.local.appendingPathComponent("covers")) }
    static func clear() { try? FileManager.default.removeItem(at: Store.local.appendingPathComponent("covers")) }

    /// Decoded about this big (the shorter side), as pixels.
    static func decode(_ d: Data, _ size: Int) -> Pixels? {
        #if canImport(CoreGraphics)
        guard let s = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { return nil }
        let most = max(Int((Double(size) * Double(max(w, h)) / Double(min(w, h))).rounded()), 1)
        guard let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: min(most, max(w, h)), kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        return pixels(i)
        #else
        return nil
        #endif
    }

    #if canImport(CoreGraphics)
    static func pixels(_ i: CGImage) -> Pixels? {
        var data = [UInt32](repeating: 0, count: i.width * i.height)
        let ok = data.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return false }
            c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
            return true
        }
        return ok ? Pixels(data, i.width, i.height) : nil
    }
    static func image(_ p: Pixels) -> CGImage? {
        let d = p.data.withUnsafeBytes { Data($0) }
        guard let from = CGDataProvider(data: d as CFData) else { return nil }
        return CGImage(width: p.w, height: p.h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: p.w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: from, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
    #endif

    /// A picture boiled down to one brightness per dot, and its main hue.
    struct Picture {
        var light: [Float]
        var hue: Float?

        /// nil if it's one flat color: nothing to draw.
        static func from(_ d: Data) -> Picture? {
            guard let p = decode(d, DOTS * 6) else { return nil }
            let side = min(p.w, p.h)
            // The middle, a little above center in a tall photo: that's where faces are.
            let x0 = (p.w - side) / 2, y0 = (p.h - side) / 4
            var light = [Float](repeating: 0, count: DOTS * DOTS)
            for y in 0..<DOTS {
                for x in 0..<DOTS {
                    let ax = x0 + x * side / DOTS, ay = y0 + y * side / DOTS
                    let bx = max(x0 + (x + 1) * side / DOTS, ax + 1), by = max(y0 + (y + 1) * side / DOTS, ay + 1)
                    var sum: Float = 0
                    for j in ay..<by { for i in ax..<bx { let (r, g, b) = p.rgb(j * p.w + i); sum += 0.114 * b + 0.587 * g + 0.299 * r } }
                    light[y * DOTS + x] = sum / Float((bx - ax) * (by - ay))
                }
            }
            let sorted = light.sorted(), lo = sorted[sorted.count * 3 / 100], hi = sorted[sorted.count * 97 / 100]
            if hi - lo < 0.05 { return nil }
            for i in light.indices { light[i] = ((light[i] - lo) / (hi - lo)).clamped(0, 1) }
            return Picture(light: light, hue: mainColor(p).flatMap { $0.much > 0.3 ? hslOf($0.color).h : nil })
        }

        static func made(_ f: (Float, Float) -> Float) -> Picture { Picture(light: (0..<(DOTS * DOTS)).map { f((Float($0 % DOTS) + 0.5) / Float(DOTS), (Float($0 / DOTS) + 0.5) / Float(DOTS)).clamped(0.04, 1) }, hue: nil) }

        /// Something abstract, the same every time for the same seed.
        static func pattern(_ kind: Int, _ seed: [UInt8]) -> Picture {
            func s(_ i: Int) -> Float { Float(seed[i % 20]) / 255 }
            let cx = 0.25 + 0.5 * s(4), cy = 0.18 + 0.3 * s(5), turn = s(6) * 2 * .pi
            func away(_ x: Float, _ y: Float) -> Float { ((x - cx) * (x - cx) + (y - cy) * (y - cy)).squareRoot() }
            switch kind {
            case 0: return made { x, y in (0.5 + 0.5 * sin(away(x, y) * (20 + 14 * s(7)) - turn)) * (1.05 - 0.6 * away(x, y)) } // rings spreading from a point
            case 1: return made { x, y in 0.5 + 0.5 * sin(y * (13 + 8 * s(7)) + sin(x * (4 + 4 * s(8)) + turn) * 1.7) } // rolling waves
            case 2: return made { x, y in away(x, y) >= 0.24 + 0.08 * s(7) ? 0.22 - 0.2 * y : y > cy && sin(y * y * 150) > 0.35 ? 0.16 : 1 - 0.55 * (y - cy + 0.3) } // a sun behind bands
            case 3: return made { x, y in 0.5 + 0.5 * sin(atan2(y - cy, x - cx) * Float(2 + seed[7] % 3) + away(x, y) * 15 + turn) } // a spiral
            case 4: return made { x, y in // drops melting into each other
                var sum: Float = 0
                for i in 0..<5 { let a = x - s(8 + 2 * i), b = y - 0.8 * s(9 + 2 * i); sum += 0.013 / (a * a + b * b + 0.004) }
                return sum < 0.55 ? sum * 0.35 : 0.35 + 0.4 * min(sum, 1.6)
            }
            case 5: return made { x, y in // hills under a moon
                if away(x, y) < 0.13 { return 1 }
                guard let i = (0..<3).first(where: { i in let f = Float(i); return y <= 0.42 + 0.14 * f + 0.09 * sin(x * (5 + 3 * s(7 + i)) + 6 * s(10 + i)) }) else { return 0.9 }
                return i == 0 ? 0.10 : 0.30 + 0.2 * Float(i)
            }
            default: return made { x, y in // a chart: bars
                let bar = Int(x * 7), tall = 0.25 + 0.09 * Float(bar) + 0.2 * s(8 + bar)
                return x * 7 - Float(bar) > 0.78 ? 0.06 : 1 - y < tall + 0.15 ? 0.55 + 0.45 * (1 - y) : 0.10
            }
            }
        }
    }

    /// The background and its dots, pixel by pixel. `dim` fades the dots and `shade` darkens everything, by where.
    private static func dots(_ light: [Float], _ columns: Int, _ rows: Int, _ width: Int, _ hue: Float, _ dim: (Float, Float) -> Float, _ shade: (Float, Float) -> Float) -> Pixels {
        let grey = hue < 0
        func tone(_ s: Float, _ l: Float) -> UInt32 { hslInt(max(hue, 0), grey ? 0 : s, l) }
        let cell = Float(width) / Float(columns), height = Int((cell * Float(rows)).rounded()), all = 0..<(rows * columns)
        func at(_ i: Int) -> (Float, Float) { ((Float(i % columns) + 0.5) / Float(columns), (Float(i / columns) + 0.5) / Float(rows)) }
        let radius = all.map { cell * 0.5 * (0.30 + 0.64 * light[$0].squareRoot()) }
        let alpha = all.map { i -> Float in let (u, v) = at(i); return dim(u, v) * (0.45 + 0.55 * light[i]) }
        let dark = all.map { i -> Float in let (u, v) = at(i); return shade(u, v) }
        let color = all.map { i -> UInt32 in let l = light[i]; return tone(0.62 + 0.2 * l, grey ? 0.28 + 0.42 * l : 0.30 + 0.35 * l) }
        let top = tone(0.72, grey ? 0.16 : 0.22), bottom = tone(0.78, grey ? 0.07 : 0.12), deep = tone(0.8, 0.06)
        var data = [UInt32](repeating: 0, count: width * height)
        data.withUnsafeMutableBufferPointer { d in
            for y in 0..<height {
                let back = blend(top, bottom, (Float(y) + 0.5) / Float(height)), row = min(Int(Float(y) / cell), rows - 1), dy = Float(y) + 0.5 - (Float(row) + 0.5) * cell
                for x in 0..<width {
                    let c = min(Int(Float(x) / cell), columns - 1), i = row * columns + c
                    let dx = Float(x) + 0.5 - (Float(c) + 0.5) * cell
                    let on = alpha[i] * (radius[i] - (dx * dx + dy * dy).squareRoot() + 0.5).clamped(0, 1)
                    d[y * width + x] = blend(on > 0 ? blend(back, color[i], on) : back, deep, dark[i])
                }
            }
        }
        return Pixels(data, width, height)
    }

    private static func blend(_ a: UInt32, _ b: UInt32, _ t: Float) -> UInt32 {
        let k = Int32(t * 256)
        func m(_ s: UInt32) -> UInt32 { let x = Int32(a >> s & 255), y = Int32(b >> s & 255); return UInt32(x + (((y - x) * k) >> 8)) }
        let r: UInt32 = m(16) &<< 16, g: UInt32 = m(8) &<< 8, full: UInt32 = 0xFF000000
        return full | r | g | m(0)
    }

    /// A mix's cover: a picture as dots. The dots step back behind the letters, and it's a little deeper under them.
    static func mix(_ picture: Picture?, _ hue: Float, _ size: Int) -> Pixels {
        func round(_ u: Float, _ v: Float) -> Float { let x = u - 0.5, y = v - 0.4; return 0.85 - 1.7 * (x * x + y * y).squareRoot() }
        func back(_ u: Float, _ v: Float) -> Float { 1 - 0.62 * ((v - 0.6) / 0.25).clamped(0, 1) }
        func deeper(_ u: Float, _ v: Float) -> Float { 0.55 * ((v - 0.5) / 0.5).clamped(0, 1) }
        let p: Picture = picture ?? Picture.made(round)
        return dots(p.light, DOTS, DOTS, max(size, 252), hue, back, deeper)
    }
    /// Any picture as dots in one color: `f` is how bright it is where.
    static func dotted(_ hue: Float, _ size: Int, _ f: (Float, Float) -> Float) -> Pixels { mix(.made(f), hue, size) }

    /// A cover for a playlist made by YouTube itself: a pattern of its own, always the same one.
    static func list(_ id: String, _ chart: Bool, _ size: Int) -> Pixels {
        let seed = sha1(Array(id.utf8))
        return mix(.pattern(chart ? 6 : Int(seed[1]) % 6, seed), Float((Int(seed[2]) * 256 + Int(seed[3])) % 360), size)
    }

    /// The hues for pictures without a color of their own, and when two would look the same.
    private static let HUES: [Double] = [198, 52, 232, 342, 152, 28, 276, 8, 96, 310, 176, 72]

    /// What a picture's hue is: nil when there's no picture, below 0 when it's grey.
    static func hueOf(_ url: String) async -> Double? { await bytes(url).flatMap { Picture.from($0) }.map { Double($0.hue ?? -1) } }

    /// The picture's own hue if nothing near it is taken yet, else the next free one. Below 0 is grey.
    static func pickHue(_ own: Double?, _ used: inout [Double]) -> Double {
        let had = used
        func free(_ h: Double) -> Bool { had.allSatisfy { u in u < 0 || abs(((h - u + 540).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) - 180) >= 24 } }
        let pick: Double
        if let own, own >= 0, free(own) { pick = own } else if let own, own < 0, !had.contains(-1) { pick = -1 } // one black and white cover per page
        else { pick = HUES.first(where: free) ?? HUES[used.count % HUES.count] }
        used.append(pick)
        return pick
    }

    // MARK: - moods and genres

    private struct Genre { let picture: String, hue: Float, words: [String] }
    /// Words a name may contain, its picture, and its hue (below 0 is grey). The first match wins.
    private static let GENRES: [Genre] = ([
        ("🌊", 180, "chill,relax"), ("🎄", 135, "christmas,holiday"), ("🚗", 208, "commute,travel,road trip,drive"), ("⚡", 48, "energize,energy,boost"), ("🌞", 24, "feel good,happy"), ("🎯", 190, "focus,study"), ("🎮", 268, "gaming,game"),
        ("🎃", 30, "halloween"), ("🕎", 222, "hanukkah"), ("🪩", 312, "party"), ("❤", 345, "romance,love,valentine"), ("🌧", 214, "sad,rainy"), ("🌙", 246, "sleep,bedtime"), ("🏋", 8, "workout,fitness"), ("🏖", 42, "summer,beach"),
        ("🌈", 300, "pride"), ("🎆", 265, "new year"), ("🦃", 26, "thanksgiving"), ("🪘", 32, "african,afro"), ("star", 162, "arabic"), ("🪷", 328, "bollywood,indian,desi"), ("🎸", 226, "blues"), ("🦜", 112, "brazil,samba"), ("🕊", 204, "christian,gospel"),
        ("🎻", 36, "classical"), ("🐎", 20, "country,americana"), ("🎛", 286, "dance,electronic,edm,house"), ("📼", 302, "decades,0s"), ("🧸", 40, "family,kids,children"), ("🪕", 84, "folk,acoustic"), ("🗼", 232, "franco,french"),
        ("🎤", 14, "hip-hop,hip hop,rap"), ("📻", 172, "indie,alternative"), ("🌸", 338, "j-pop,japan,anime"), ("🫰", 290, "k-pop,korea"), ("🎷", 256, "jazz"), ("🪇", 4, "latin,reggaeton,salsa"), ("🏮", 0, "mando,canto,c-pop"), ("💀", -1, "metal"),
        ("🎙", 274, "r&b,soul"), ("🌴", 122, "reggae,caribbean"), ("🤘", 356, "rock,punk"), ("🎹", 196, "songwriter,producer"), ("🎭", 50, "soundtrack,musical,film"), ("🎈", 320, "pop"), ("🚀", 200, "new release"), ("👑", 46, "chart"), ("🎙", 150, "podcast"),
    ] as [(String, Float, String)]).map { Genre(picture: $0.0, hue: $0.1, words: $0.2.cut(",")) }

    private static func genreOf(_ title: String) -> (String, Float) {
        let name = title.lowercased()
        // One it doesn't know: a record, in a color of its own.
        return GENRES.first { g in g.words.contains { name.contains($0) } }.map { ($0.picture, $0.hue) } ?? ("💿", Float(name.utf16.reduce(17) { ($0 * 31 + Int($1)) & 0xFFFF } % 360))
    }
    static func genreHue(_ title: String) -> Float { genreOf(title).1 }

    /// `dotted`: drawn in dots, else in plain colors. `icons`: with a picture of the genre. `own`: this hue instead of the genre's.
    static func genre(_ title: String, _ width: Int, dotted: Bool, icons: Bool, own: Float?) -> Pixels {
        let (picture, usual) = genreOf(title), hue = own ?? usual
        let lines = icons ? lines(picture) : nil
        if !dotted { return plain(lines, max(width, 336), hue) }
        let light = (0..<(COLUMNS * ROWS)).map { i -> Float in
            guard let lines else { return 0 }
            let x = i % COLUMNS, y = i / COLUMNS
            var sum: Float = 0
            for k in 0..<(FINE * FINE) { let at = (y * FINE + k / FINE) * COLUMNS * FINE + x * FINE + k % FINE; sum += max(lines.0[at], lines.1[at] ? 0 : 0.384) }
            let dx = (Float(x) + 0.5) / Float(COLUMNS) - 0.71, dy = ((Float(y) + 0.5) / Float(ROWS) - 0.44) * 0.62
            return (0.03 + 0.17 * exp(-(dx * dx + dy * dy) / 0.09) + sum / Float(FINE * FINE)).clamped(0, 1)
        }
        func part(_ v: Float, _ from: Float, _ over: Float) -> Float { ((v - from) / over).clamped(0, 1) }
        // The dots step back behind the letters, less so under the picture on the right.
        return dots(light, COLUMNS, ROWS, max(width, 336), hue, { u, v in 1 - 0.5 * part(v, 0.5, 0.3) * (1 - 0.65 * part(u, 0.5, 0.3)) }, { u, v in 0.6 * part(v, 0.4, 0.6) * (1 - 0.45 * part(u, 0.45, 0.4)) })
    }

    /// A card in plain colors: its picture as bright lines over a softer inside.
    private static func plain(_ picture: ([Float], [Bool])?, _ width: Int, _ hue: Float) -> Pixels {
        let w = COLUMNS * FINE, h = ROWS * FINE, grey = hue < 0
        func tone(_ s: Float, _ l: Float) -> UInt32 { hslInt(max(hue, 0), grey ? 0 : s, l) }
        let top = tone(0.58, 0.34), bottom = tone(0.64, 0.17), ink = tone(0.72, 0.84), height = width * ROWS / COLUMNS
        var data = [UInt32](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let u = (Float(x) + 0.5) / Float(width), v = (Float(y) + 0.5) / Float(height)
                var c = blend(top, bottom, (0.35 * u + 0.65 * v).clamped(0, 1))
                if let picture {
                    // Between the four points around it, so it's smooth at any size.
                    let fx = max(u * Float(w) - 0.5, 0), fy = max(v * Float(h) - 0.5, 0), x0 = min(Int(fx), w - 2), y0 = min(Int(fy), h - 2), dx = min(fx - Float(x0), 1), dy = min(fy - Float(y0), 1)
                    func at(_ x: Int, _ y: Int) -> Float { max(picture.0[y * w + x], picture.1[y * w + x] ? 0 : 0.30) }
                    let l = (at(x0, y0) * (1 - dx) + at(x0 + 1, y0) * dx) * (1 - dy) + (at(x0, y0 + 1) * (1 - dx) + at(x0 + 1, y0 + 1) * dx) * dy
                    let a = u - 0.71, b = (v - 0.44) * 0.62
                    c = blend(c, ink, 0.10 * exp(-(a * a + b * b) / 0.06))
                    // It steps back behind the name.
                    c = blend(c, ink, 0.62 * l * (1 - 0.55 * ((v - 0.55) / 0.4).clamped(0, 1)))
                }
                data[y * width + x] = c
            }
        }
        return Pixels(data, width, height)
    }

    /// A genre's picture, small, turned a little, in its corner: how bright its lines are, and what lies outside of it.
    private static func lines(_ picture: String) -> ([Float], [Bool])? {
        #if canImport(CoreGraphics)
        let w = COLUMNS * FINE, h = ROWS * FINE
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        c.setFillColor(gray: 0, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        // (Its lower left corner is the origin here.)
        c.translateBy(x: CGFloat(w) * 0.71, y: CGFloat(h) * 0.56)
        c.rotate(by: 7 * .pi / 180)
        func fit(_ pw: CGFloat, _ ph: CGFloat) -> CGFloat { min(CGFloat(h) * 0.82 / ph, CGFloat(w) * 0.56 / pw) }
        if picture == "star" {
            let k = fit(141.4, 141.4)
            c.scaleBy(x: k, y: k)
            for (r, g) in [(50.0, 1.0), (41, 0), (26, 1), (19, 0)] {
                c.setFillColor(gray: g, alpha: 1)
                for n in 0..<2 { c.saveGState(); c.rotate(by: CGFloat(n) * .pi / 4); c.fill(CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)); c.restoreGState() }
            }
            c.setFillColor(gray: 1, alpha: 1)
            c.fillEllipse(in: CGRect(x: -8, y: -8, width: 16, height: 16))
        } else {
            guard let d = pictures, let from = CGDataProvider(data: d as CFData), let font = CGFont(from) else { return nil }
            let face = CTFontCreateWithGraphicsFont(font, 100, nil, nil)
            var units = Array(picture.unicodeScalars.first!.utf16), glyphs = [CGGlyph](repeating: 0, count: 2)
            guard CTFontGetGlyphsForCharacters(face, &units, &glyphs, units.count), let path = CTFontCreatePathForGlyph(face, glyphs[0], nil) else { return nil }
            let b = path.boundingBoxOfPath
            if b.isEmpty { return nil }
            let k = fit(b.width, b.height)
            c.scaleBy(x: k, y: k)
            c.translateBy(x: -b.midX, y: -b.midY)
            c.setFillColor(gray: 1, alpha: 1)
            c.addPath(path)
            c.fillPath()
        }
        guard let bytes = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let line = (0..<(w * h)).map { Float(bytes[$0]) / 255 }
        // What can't be reached from the edge is inside the picture.
        var outside = [Bool](repeating: false, count: w * h), next: [Int] = []
        for x in 0..<w { next += [x, (h - 1) * w + x] }
        for y in 0..<h { next += [y * w, y * w + w - 1] }
        while let i = next.popLast() {
            if outside[i] || line[i] > 0.5 { continue }
            outside[i] = true
            let x = i % w, y = i / w
            if x > 0 { next.append(i - 1) }
            if x + 1 < w { next.append(i + 1) }
            if y > 0 { next.append(i - w) }
            if y + 1 < h { next.append(i + w) }
        }
        return (line, outside)
        #else
        return nil
        #endif
    }

    /// What an address of Yield's own shows, about `size` pixels wide.
    static func make(_ url: String, _ size: Int) async -> Pixels? {
        let kind = url.before(":"), rest = url.after(":")
        switch kind {
        case "dots": return mix(await bytes(rest.after("|", or: "")).flatMap { Picture.from($0) }, Float(rest.before("|")) ?? -1, size)
        // "genre:11|210|Chill": in dots or not, with its picture or not, and a hue (or none).
        case "genre":
            let p = rest.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            return p.count < 3 ? genre(rest, size, dotted: true, icons: true, own: nil) : genre(p[2], size, dotted: p[0].hasPrefix("1"), icons: p[0].hasSuffix("1"), own: Float(p[1]))
        // "wave:3:212:1": the style, the hue, and whether it's in dots.
        case "wave": let p = rest.before("|").cut(":"); return Presets.paint((Int(p[0]) ?? 0) % Presets.STYLES, p[safe: 1].flatMap { Float($0) } ?? -1, p[safe: 2] == "1", size)
        case "list": return list(rest.before("|"), false, size)
        case "chart": return list(rest.before("|"), true, size)
        default: return nil
        }
    }

    /// Breaks a title into lines, whichever way lets the letters be biggest.
    static func breakLines(_ title: String, _ most: Int, _ size: ([String]) -> Double) -> [String] {
        let words = title.uppercased().replacingOccurrences(of: "& ", with: "&\u{a0}").split(separator: " ").prefix(7).map(String.init)
        guard let first = words.first else { return [""] }
        var best = (0.0, [words.joined(separator: " ")])
        for breaks in 0..<(1 << (words.count - 1)) {
            var lines = [first]
            for i in words.indices.dropFirst() { if breaks >> (i - 1) & 1 == 1 { lines.append(words[i]) } else { lines[lines.count - 1] += " \(words[i])" } }
            if lines.count <= most { let s = size(lines); if s > best.0 + 0.5 { best = (s, lines) } }
        }
        return best.1
    }

    /// What a cover gives the page behind it.
    static func moodOf(_ url: String) async -> Mood? {
        if isDrawn(url) { return await make(url, 64).map { mood(shrink($0, 48)) } }
        return await bytes(url).flatMap { decode($0, 48) }.map { mood($0) }
    }
    private static func shrink(_ p: Pixels, _ n: Int) -> Pixels {
        if p.w <= n { return p }
        let k = p.w / n, w = p.w / k, h = p.h / k
        return Pixels((0..<(w * h)).map { p.data[($0 / w) * k * p.w + ($0 % w) * k] }, w, h)
    }
}

func folderSize(_ u: URL) -> Int {
    guard let all = try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
    return all.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
}
