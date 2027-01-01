// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

@testable import Core
import Foundation

/// Fetches songs the way the app does and takes every one of them apart, for a computer at home: YouTube doesn't give its songs to GitHub's.
/// Built together with Core by the workflow (`what` = probe).   probe <folder for what it keeps> [what to search for …]
@main struct Probe {
    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        var words = Array(CommandLine.arguments.dropFirst())
        let dir = URL(fileURLWithPath: words.isEmpty ? "probe-data" : words.removeFirst())
        Store.open(data: dir.appendingPathComponent("data"), local: dir.appendingPathComponent("local"))
        Store.speak = { print("   log: \($0)") }
        Yt.open(Store.local)
        Offline.open()
        if words.isEmpty { words = ["flashing lights kanye west", "blinding lights the weeknd", "get lucky daft punk"] }
        for (n, q) in words.enumerated() {
            do {
                guard let s = try await Ytm.searchSongs(q).first else { print("nothing for \(q)"); continue }
                Yt.quality = [.high, .normal, .saver][n % 3]
                print("\(s.title) by \(s.artist), \(clock(s.duration)), \(Yt.quality)")
                let from = Date()
                func ms() -> Int { Int(Date().timeIntervalSince(from) * 1000) }
                let source = try await Yt.audio(s)
                print("   an address after \(ms()) ms")
                if case .coming(let f) = source {
                    while !f.canStart(Date().timeIntervalSince(from)), f.failed == nil { try await Task.sleep(nanoseconds: 3_000_000) }
                    print("   it could start after \(ms()) ms: \(f.id).\(f.ext), \(f.length) bytes, \(f.seconds) s")
                    while f.available < f.length, f.failed == nil, ms() < 60_000 { try await Task.sleep(nanoseconds: 20_000_000) }
                    print("   all of it after \(ms()) ms: \(f.available) of \(f.length)\(f.failed.map { ", failed: \($0)" } ?? "")")
                }
                guard let u = try Unpack.open(source) else { print("   it can't be taken apart"); continue }
                var packets = 0, bytes = 0, last = 0.0
                while let p = try u.next() { packets += 1; bytes += p.data.count; last = p.time }
                print("   \(u.form.name), \(u.form.rate) Hz, \(u.form.channels) channels, \(packets) packets, \(bytes) bytes, the last at \(String(format: "%.2f", last)) of \(String(format: "%.2f", u.seconds)) s; loudness \(Yt.loudness(of: s).map { String(format: "%.1f", $0) } ?? "unknown")")
                try u.seek(u.seconds / 2)
                if let p = try u.next() { print("   from the middle: \(String(format: "%.2f", p.time)) s") }
            } catch { print("   \(q): \(said(error)) (\(error))") }
        }
        do {
            guard let s = try await Ytm.searchSongs("levitating dua lipa").first else { return }
            let from = Date()
            try await Offline.download(s, stop: { false }, part: { _ in })
            print("downloaded \(s.title) in \(Int(Date().timeIntervalSince(from) * 1000)) ms: \(Offline.has(s.key)), \(Offline.size()) bytes")
        } catch { print("download: \(said(error))") }
        Store.settle()
    }
}
