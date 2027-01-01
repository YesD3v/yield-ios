// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// Small JSON files, written to a temporary file and swapped in, so a crash can't break them. Same names and shapes as in every Yield.
enum Store {
    private(set) static var data = URL(fileURLWithPath: NSTemporaryDirectory())
    /// What can always be downloaded again.
    private(set) static var local = URL(fileURLWithPath: NSTemporaryDirectory())

    private static let writer = DispatchQueue(label: "store", qos: .utility)
    private static let waiting = Guarded<[String: () -> Json]>([:])

    static func open(data: URL, local: URL) {
        self.data = data
        self.local = local
        for d in [data, local] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    }

    static func load(_ name: String) -> Json {
        let f = data.appendingPathComponent(name)
        guard let d = try? Data(contentsOf: f) else { return .none }
        do { return try Json.parse(d) } catch {
            log("\(name) couldn't be read (\(error)); kept as \(name).broken")
            let broken = data.appendingPathComponent("\(name).broken")
            try? FileManager.default.removeItem(at: broken)
            try? FileManager.default.copyItem(at: f, to: broken)
            return .none
        }
    }

    /// Hears of everything that's saved (see Sync).
    static let stirred = Guarded<(@Sendable (String) -> Void)?>(nil)

    /// Written soon, off the caller's thread; asked for again before that, it's written once. `value` has to be safe to read from there.
    static func save(_ name: String, _ value: @escaping () -> Json) {
        stirred.value?(name)
        let first = waiting.with { w -> Bool in let was = w.updateValue(value, forKey: name); return was == nil }
        guard first else { return }
        writer.async { if let v = waiting.with({ $0.removeValue(forKey: name) }) { write(name, v()) } }
    }

    private static func write(_ name: String, _ value: Json) {
        do { try value.data.write(to: data.appendingPathComponent(name), options: .atomic) } catch { log("\(name) couldn't be saved: \(error.localizedDescription)") }
    }

    /// Waits until everything that's still to be written is.
    static func settle() { writer.sync {} }

    private static let logged = NSLock()
    static var speak: ((String) -> Void)?
    static func log(_ line: String) {
        logged.withLock {
            let dir = local.appendingPathComponent("logs")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let f = dir.appendingPathComponent("yield.log")
            if let size = (try? FileManager.default.attributesOfItem(atPath: f.path))?[.size] as? Int, size > 1 << 19 {
                let old = dir.appendingPathComponent("yield.old.log")
                try? FileManager.default.removeItem(at: old)
                try? FileManager.default.moveItem(at: f, to: old)
            }
            let bytes = Data("\(now()) \(line)\n".utf8)
            if let h = try? FileHandle(forWritingTo: f) { _ = try? h.seekToEnd(); try? h.write(contentsOf: bytes); try? h.close() } else { try? bytes.write(to: f) }
        }
        speak?(line)
    }

    private static let clock = Guarded<ISO8601DateFormatter>(ISO8601DateFormatter())
    static func now() -> String { at(Date()) }
    static func at(_ d: Date) -> String { clock.with { $0.string(from: d) } }
    /// Reads "2026-12-24T10:00:00Z", with parts of a second or without.
    static func date(_ s: String?) -> Date? {
        guard var s, s.count >= 19 else { return nil }
        if let dot = s.firstIndex(of: ".") { s = String(s[..<dot]) + "Z" }
        if !s.hasSuffix("Z"), !s.dropFirst(19).contains("+"), !s.dropFirst(19).contains("-") { s += "Z" }
        return clock.with { $0.date(from: s) }
    }
    static func daysSince(_ s: String?) -> Double { date(s).map { Date().timeIntervalSince($0) / 86_400 } ?? 1e9 }
    static var seconds: Int { Int(Date().timeIntervalSince1970) }
    static var today: Int { seconds / 86_400 }
}
