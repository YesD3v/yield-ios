// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

extension String {
    func before(_ d: String) -> String { range(of: d).map { String(self[..<$0.lowerBound]) } ?? self }
    func after(_ d: String, or: String? = nil) -> String { range(of: d).map { String(self[$0.upperBound...]) } ?? or ?? self }
    func beforeLast(_ d: String) -> String { range(of: d, options: .backwards).map { String(self[..<$0.lowerBound]) } ?? self }
    func afterLast(_ d: String, or: String? = nil) -> String { range(of: d, options: .backwards).map { String(self[$0.upperBound...]) } ?? or ?? self }
    func without(prefix p: String) -> String { hasPrefix(p) ? String(dropFirst(p.count)) : self }
    func without(suffix p: String) -> String { hasSuffix(p) ? String(dropLast(p.count)) : self }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Itself, unless there's nothing in it.
    var some: String? { isEmpty ? nil : self }
    func cut(_ d: String) -> [String] { components(separatedBy: d) }
    var isDigits: Bool { !isEmpty && utf8.allSatisfy { (48...57).contains($0) } }
    /// The first letter in capitals.
    var capital: String { prefix(1).uppercased() + dropFirst() }
}

extension Array {
    /// Each only once, by what `key` says it is.
    func unique<K: Hashable>(_ key: (Element) -> K) -> [Element] { var had = Set<K>(); return filter { had.insert(key($0)).inserted } }
    func chunks(_ n: Int) -> [[Element]] { stride(from: 0, to: count, by: n).map { Array(self[$0..<Swift.min($0 + n, count)]) } }
}

extension RandomAccessCollection where Index == Int { subscript(safe i: Int) -> Element? { i >= startIndex && i < endIndex ? self[i] : nil } }

extension Comparable { func clamped(_ low: Self, _ high: Self) -> Self { Swift.min(Swift.max(self, low), high) } }

/// A thing several threads use, one at a time.
final class Guarded<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var v: T
    init(_ v: T) { self.v = v }
    @discardableResult func with<R>(_ f: (inout T) throws -> R) rethrows -> R { lock.lock(); defer { lock.unlock() }; return try f(&v) }
    var value: T { get { with { $0 } } set { with { $0 = newValue } } }
}

/// Letters and digits only, in lower case: how names are compared.
func squash(_ s: String) -> String {
    var o = String.UnicodeScalarView()
    for u in s.unicodeScalars {
        let v = u.value
        if v < 128 {
            if (48...57).contains(v) || (97...122).contains(v) { o.append(u) } else if (65...90).contains(v) { o.append(Unicode.Scalar(UInt8(v + 32))) }
        } else if u.properties.isAlphabetic || u.properties.numericType != nil { o.append(contentsOf: u.properties.lowercaseMapping.unicodeScalars) }
    }
    return String(o)
}

/// "Song (feat. X) - Remastered 2011" gives "Song".
func cleanTitle(_ title: String) -> String {
    var s = title
    if let r = s.range(of: " - "), r.lowerBound > s.startIndex { s = String(s[..<r.lowerBound]) }
    if let i = s.firstIndex(where: { $0 == "(" || $0 == "[" }), i > s.startIndex { s = String(s[..<i]) }
    return s.trimmed
}

/// Lengths are saved as "00:03:12.3450000".
func span(_ seconds: Double) -> String {
    let ms = Int64((max(seconds, 0) * 1000).rounded())
    let main = String(format: "%02lld:%02lld:%02lld", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60)
    return ms % 1000 > 0 ? main + String(format: ".%03lld0000", ms % 1000) : main
}
func span(_ text: String?) -> Double { text?.split(separator: ":").reduce(0) { $0 * 60 + (Double($1) ?? 0) } ?? 0 }

func clock(_ seconds: Double) -> String {
    let t = Int(max(seconds.isFinite ? seconds : 0, 0))
    func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
    return t >= 3600 ? "\(t / 3600):\(two(t / 60 % 60)):\(two(t % 60))" : "\(t / 60):\(two(t % 60))"
}

/// 1234567 as "1 234 567", the way the phone's language writes it.
func thousands(_ n: Int) -> String { n.formatted(.number) }

/// A pattern to find in texts.
struct Pattern: @unchecked Sendable {
    private let r: NSRegularExpression
    init(_ p: String) { r = try! NSRegularExpression(pattern: p) }
    private func whole(_ s: NSString) -> NSRange { NSRange(location: 0, length: s.length) }
    func isIn(_ s: String) -> Bool { r.firstMatch(in: s, range: whole(s as NSString)) != nil }
    /// The groups of the first place it's at.
    func first(_ s: String) -> [String]? { let n = s as NSString; return r.firstMatch(in: s, range: whole(n)).map { groups($0, n) } }
    /// Every place it's at: where that is, and its groups.
    func all(_ s: NSString) -> [(at: NSRange, groups: [String])] { r.matches(in: s as String, range: whole(s)).map { ($0.range, groups($0, s)) } }
    func replace(_ s: String, _ with: String) -> String { r.stringByReplacingMatches(in: s, range: whole(s as NSString), withTemplate: with) }
    private func groups(_ m: NSTextCheckingResult, _ s: NSString) -> [String] { (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : s.substring(with: m.range(at: $0)) } }
}

extension String {
    /// Its words, whatever stands between them.
    var words: [String] { split(whereSeparator: \.isWhitespace).map(String.init) }
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
}

/// A short name for something long, always the same one.
func shortName(_ s: String) -> String {
    var h: UInt64 = 0xcbf29ce484222325
    for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
    return String(h, radix: 16)
}

/// Does this for each, a few at a time; the answers come back in order.
func each<A, B: Sendable>(_ of: [A], atOnce: Int, _ work: @escaping (A) async -> B) async -> [B] {
    var out = [B?](repeating: nil, count: of.count)
    await withTaskGroup(of: (Int, B).self) { g in
        var next = 0
        func start() { if next < of.count { let i = next; let a = of[i]; next += 1; g.addTask { (i, await work(a)) } } }
        for _ in 0..<min(atOnce, of.count) { start() }
        while let (i, b) = await g.next() { out[i] = b; start() }
    }
    return out.compactMap { $0 }
}
