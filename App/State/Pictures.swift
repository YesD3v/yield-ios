// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import ImageIO
import UIKit

/// Covers, at about the size they're shown. Each is made once, away from the main thread, and kept as long as there's room.
final class Pictures: @unchecked Sendable {
    static let shared = Pictures()
    private let cache = NSCache<NSString, UIImage>()
    private let going = Guarded<[String: Task<UIImage?, Never>]>([:])
    private static var dir: URL { Store.local.appendingPathComponent("images") }
    private init() { cache.totalCostLimit = 40 << 20 }

    /// A few sizes only, so one picture isn't made five times.
    private static func size(_ px: Int) -> Int { [112, 226, 360, 544, 800].first { $0 >= px * 9 / 10 } ?? 1080 }
    private static func key(_ url: String, _ n: Int) -> String { "\(n) \(url)" }

    /// If it's made already.
    func ready(_ url: String, _ px: Int) -> UIImage? { cache.object(forKey: Pictures.key(url, Pictures.size(px)) as NSString) }

    func get(_ url: String, _ px: Int) async -> UIImage? {
        if url.isEmpty { return nil }
        let n = Pictures.size(px), key = Pictures.key(url, n)
        if let m = cache.object(forKey: key as NSString) { return m }
        let task = going.with { g -> Task<UIImage?, Never> in
            if let t = g[key] { return t }
            let t = Task.detached(priority: .userInitiated) { [self] () -> UIImage? in
                let m = await make(url, n)
                if let m, let c = m.cgImage { cache.setObject(m, forKey: key as NSString, cost: c.bytesPerRow * c.height) }
                going.with { $0[key] = nil }
                return m
            }
            g[key] = t
            return t
        }
        return await task.value
    }

    private func make(_ url: String, _ n: Int) async -> UIImage? {
        if Covers.isDrawn(url) { return await Covers.make(url, n).flatMap(Covers.image).map { UIImage(cgImage: $0) } }
        guard let d = await Pictures.bytes(url, n) else { return nil }
        return Pictures.decode(d, n)
    }

    /// As it came, from the phone or the internet.
    private static func bytes(_ url: String, _ n: Int) async -> Data? {
        if !url.hasPrefix("http") { return try? Data(contentsOf: Local.file(url)) }
        // Google's pictures come in the size that's needed.
        let u = Ytm.sized(url, n > 640 ? 1080 : n > 300 ? 544 : 226), f = dir.appendingPathComponent(shortName(u))
        if let d = try? Data(contentsOf: f) { return d }
        if let k = Covers.kept(url) { return k }
        guard let d = try? await Net.bytes(u), d.count > 100 else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? d.write(to: f, options: .atomic)
        return d
    }

    /// Its shorter side about this long.
    static func decode(_ d: Data, _ n: Int) -> UIImage? {
        guard let s = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { return nil }
        let most = min(n * max(w, h) / min(w, h), max(w, h))
        let o = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: most] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(s, 0, o).map { UIImage(cgImage: $0) }
    }

    /// How bright this part of it is (0...1), `from` and `to` counted from its top.
    static func bright(_ m: UIImage, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
        guard let c = m.cgImage else { return 1 }
        let high = CGFloat(c.height), band = CGRect(x: 0, y: (high * from).rounded(), width: CGFloat(c.width), height: max((high * (to - from)).rounded(), 1))
        guard let edge = c.cropping(to: band) else { return 1 }
        var p = [UInt8](repeating: 0, count: 4 * 16)
        let ok = p.withUnsafeMutableBytes { b -> Bool in
            guard let x = CGContext(data: b.baseAddress, width: 16, height: 1, bitsPerComponent: 8, bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            x.interpolationQuality = .medium
            x.draw(edge, in: CGRect(x: 0, y: 0, width: 16, height: 1))
            return true
        }
        if !ok { return 1 }
        var sum: CGFloat = 0
        for i in 0..<16 { let r = CGFloat(p[i * 4]), g = CGFloat(p[i * 4 + 1]), b = CGFloat(p[i * 4 + 2]); sum += 0.3 * r + 0.59 * g + 0.11 * b }
        return sum / (16 * 255)
    }

    static func size() -> Int { folderSize(dir) }
    func clear() { cache.removeAllObjects(); try? FileManager.default.removeItem(at: Pictures.dir) }
    func forget() { cache.removeAllObjects() }
    /// Once in a while the oldest go.
    static func trim() {
        guard let all = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentAccessDateKey, .fileSizeKey]) else { return }
        let files = all.map { u -> (URL, Date, Int) in let v = try? u.resourceValues(forKeys: [.contentAccessDateKey, .fileSizeKey]); return (u, v?.contentAccessDate ?? .distantPast, v?.fileSize ?? 0) }.sorted { $0.1 < $1.1 }
        var size = files.reduce(0) { $0 + $1.2 }
        if size < 160 << 20 { return }
        for f in files { if size < 120 << 20 { break }; size -= f.2; try? FileManager.default.removeItem(at: f.0) }
    }
}
