// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// Any JSON value, read without checking first: whatever isn't there is nothing, all the way down. Objects keep the order they came in.
enum Json: @unchecked Sendable {
    case none
    case bool(Bool)
    case whole(Int64)
    case number(Double)
    case text(String)
    case array([Json])
    case object(Fields)

    final class Fields: @unchecked Sendable {
        let keys: [String]
        let values: [Json]
        private let places: [String: Int]?
        init(_ keys: [String], _ values: [Json]) {
            self.keys = keys
            self.values = values
            places = keys.count > 24 ? Dictionary(zip(keys, keys.indices), uniquingKeysWith: { $1 }) : nil
        }
        func has(_ key: String) -> Int? { places.map { $0[key] } ?? keys.firstIndex(of: key) }
        subscript(key: String) -> Json { has(key).map { values[$0] } ?? .none }
    }

    subscript(key: String) -> Json { if case .object(let f) = self { return f[key] }; return .none }
    subscript(at: Int) -> Json { if case .array(let a) = self, a.indices.contains(at) { return a[at] }; return .none }

    var str: String? { if case .text(let s) = self { return s }; return nil }
    var num: Double? { switch self { case .whole(let i): return Double(i); case .number(let d): return d; default: return nil } }
    var long: Int64? { switch self { case .whole(let i): return i; case .number(let d): return d.isFinite && abs(d) < 9e18 ? Int64(d) : nil; default: return nil } }
    var int: Int? { long.map { Int($0) } }
    var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    var isNull: Bool { if case .none = self { return true }; return false }
    var list: [Json] { if case .array(let a) = self { return a }; return [] }
    /// An object's fields, in their order.
    var map: [(key: String, value: Json)] { if case .object(let f) = self { return zip(f.keys, f.values).map { ($0, $1) } }; return [] }
    /// Itself, unless there's nothing: for `a.there ?? b`.
    var there: Json? { isNull ? nil : self }
    var strings: [String] { list.compactMap(\.str) }

    /// "/a/0/b"
    func at(_ path: String) -> Json {
        var here = self
        for p in path.split(separator: "/") {
            switch here {
            case .object(let f): here = f[String(p)]
            case .array: here = Int(p).map { here[$0] } ?? .none
            default: return .none
            }
        }
        return here
    }

    /// The first value with this name, wherever it is (depth first, in order).
    func find(_ key: String) -> Json? {
        switch self {
        case .object(let f):
            if let i = f.has(key) { return f.values[i] }
            for x in f.values { if let r = x.find(key) { return r } }
        case .array(let a): for x in a { if let r = x.find(key) { return r } }
        default: break
        }
        return nil
    }

    /// Every value with this name.
    func findAll(_ key: String) -> [Json] {
        var out: [Json] = []
        func walk(_ v: Json) {
            switch v {
            case .object(let f): for (i, k) in f.keys.enumerated() { if k == key { out.append(f.values[i]) } else { walk(f.values[i]) } }
            case .array(let a): a.forEach(walk)
            default: break
            }
        }
        walk(self)
        return out
    }

    // MARK: - writing

    var data: Data { var o: [UInt8] = []; put(&o); return Data(o) }
    var written: String { String(decoding: data, as: UTF8.self) }

    private func put(_ o: inout [UInt8]) {
        switch self {
        case .none: o += Array("null".utf8)
        case .bool(let b): o += Array((b ? "true" : "false").utf8)
        case .whole(let i): o += Array(String(i).utf8)
        case .number(let d): o += Array((d.isFinite ? "\(d)" : "null").utf8)
        case .text(let s): Json.quote(s, &o)
        case .array(let a):
            o.append(91)
            for (i, x) in a.enumerated() { if i > 0 { o.append(44) }; x.put(&o) }
            o.append(93)
        case .object(let f):
            o.append(123)
            for i in f.keys.indices { if i > 0 { o.append(44) }; Json.quote(f.keys[i], &o); o.append(58); f.values[i].put(&o) }
            o.append(125)
        }
    }
    private static func quote(_ s: String, _ o: inout [UInt8]) {
        o.append(34)
        for c in s.utf8 {
            switch c {
            case 34: o += [92, 34]
            case 92: o += [92, 92]
            case 10: o += [92, 110]
            case 13: o += [92, 114]
            case 9: o += [92, 116]
            case 0..<32: o += Array("\\u00".utf8); o += Array((c < 16 ? "0" : "").utf8) + Array(String(c, radix: 16).utf8)
            default: o.append(c)
            }
        }
        o.append(34)
    }

    // MARK: - reading

    static func parse(_ text: String) throws -> Json { try parse(Data(text.utf8)) }
    static func parse(_ data: Data) throws -> Json {
        try data.withUnsafeBytes { raw in
            var r = Reader(b: raw.bindMemory(to: UInt8.self))
            return try r.whole()
        }
    }

    /// Reads UTF-8 as it comes from the network.
    private struct Reader {
        let b: UnsafeBufferPointer<UInt8>
        var i = 0
        /// Names come again and again: each is made once.
        var known: [UInt64: String] = [:]

        init(b: UnsafeBufferPointer<UInt8>) { self.b = b; if b.count > 2, b[0] == 0xEF, b[1] == 0xBB { i = 3 } }

        mutating func whole() throws -> Json {
            let v = try value(0)
            space()
            if i < b.count { throw bad() }
            return v
        }
        func bad() -> Trouble { .other("not JSON at \(i)") }
        mutating func space() { while i < b.count, b[i] <= 32 { i += 1 } }
        mutating func word(_ w: StaticString, _ v: Json) throws -> Json {
            let n = w.utf8CodeUnitCount
            guard i + n <= b.count else { throw bad() }
            for k in 0..<n where b[i + k] != w.utf8Start[k] { throw bad() }
            i += n
            return v
        }

        mutating func value(_ deep: Int) throws -> Json {
            space()
            guard i < b.count, deep < 400 else { throw bad() }
            switch b[i] {
            case 123:
                i += 1
                var keys: [String] = [], values: [Json] = []
                space()
                if i < b.count, b[i] == 125 { i += 1; return .object(Fields([], [])) }
                while true {
                    space()
                    keys.append(try name())
                    space()
                    guard i < b.count, b[i] == 58 else { throw bad() }
                    i += 1
                    values.append(try value(deep + 1))
                    space()
                    guard i < b.count else { throw bad() }
                    i += 1
                    if b[i - 1] == 44 { continue }
                    if b[i - 1] == 125 { return .object(Fields(keys, values)) }
                    throw bad()
                }
            case 91:
                i += 1
                var l: [Json] = []
                space()
                if i < b.count, b[i] == 93 { i += 1; return .array(l) }
                while true {
                    l.append(try value(deep + 1))
                    space()
                    guard i < b.count else { throw bad() }
                    i += 1
                    if b[i - 1] == 44 { continue }
                    if b[i - 1] == 93 { return .array(l) }
                    throw bad()
                }
            case 34: return .text(try string())
            case 116: return try word("true", .bool(true))
            case 102: return try word("false", .bool(false))
            case 110: return try word("null", .none)
            default: return try number()
            }
        }

        mutating func number() throws -> Json {
            let from = i
            var whole = true
            loop: while i < b.count {
                switch b[i] {
                case 48...57, 45, 43: i += 1
                case 46, 101, 69: whole = false; i += 1
                default: break loop
                }
            }
            guard i > from else { throw bad() }
            let s = String(decoding: b[from..<i], as: UTF8.self)
            if whole, let n = Int64(s) { return .whole(n) }
            guard let d = Double(s) else { throw bad() }
            return .number(d)
        }

        mutating func name() throws -> String {
            guard i < b.count, b[i] == 34 else { throw bad() }
            var j = i + 1, h: UInt64 = 0xcbf29ce484222325
            while j < b.count, b[j] != 34, b[j] != 92 { h = (h ^ UInt64(b[j])) &* 0x100000001b3; j += 1 }
            guard j < b.count, b[j] == 34 else { return try string() }
            let n = j - i - 1
            if let s = known[h], s.utf8.count == n { i = j + 1; return s }
            let s = String(decoding: b[(i + 1)..<j], as: UTF8.self)
            known[h] = s
            i = j + 1
            return s
        }

        mutating func string() throws -> String {
            guard i < b.count, b[i] == 34 else { throw bad() }
            i += 1
            let from = i
            while i < b.count, b[i] != 34, b[i] != 92 { i += 1 }
            guard i < b.count else { throw bad() }
            if b[i] == 34 { i += 1; return String(decoding: b[from..<(i - 1)], as: UTF8.self) }
            var o = Array(b[from..<i])
            var high: UInt32 = 0
            while true {
                guard i < b.count else { throw bad() }
                if b[i] == 34 { i += 1; return String(decoding: o, as: UTF8.self) }
                if b[i] == 92 {
                    guard i + 1 < b.count else { throw bad() }
                    let c = b[i + 1]
                    i += 2
                    switch c {
                    case 110: o.append(10)
                    case 116: o.append(9)
                    case 114: o.append(13)
                    case 98: o.append(8)
                    case 102: o.append(12)
                    case 117:
                        guard i + 4 <= b.count, let u = UInt32(String(decoding: b[i..<(i + 4)], as: UTF8.self), radix: 16) else { throw bad() }
                        i += 4
                        if u >= 0xD800, u < 0xDC00 { high = u; continue }
                        var full = u
                        if u >= 0xDC00, u < 0xE000 { full = high > 0 ? 0x10000 + ((high - 0xD800) << 10) + (u - 0xDC00) : 0xFFFD }
                        high = 0
                        o += Array(String(Character(Unicode.Scalar(full) ?? "\u{FFFD}")).utf8)
                    default: o.append(c)
                    }
                } else { o.append(b[i]); i += 1 }
            }
        }
    }
}

/// Things that can be written as JSON.
protocol JsonOut { var json: Json { get } }
extension Json: JsonOut { var json: Json { self } }
extension String: JsonOut { var json: Json { .text(self) } }
extension Int: JsonOut { var json: Json { .whole(Int64(self)) } }
extension Int64: JsonOut { var json: Json { .whole(self) } }
extension Double: JsonOut { var json: Json { .number(self) } }
extension Bool: JsonOut { var json: Json { .bool(self) } }
extension Array: JsonOut where Element: JsonOut { var json: Json { .array(map(\.json)) } }
extension Dictionary: JsonOut where Key == String, Value: JsonOut { var json: Json { let all = sorted { $0.key < $1.key }; return .object(.init(all.map(\.key), all.map(\.value.json))) } }

func obj(_ of: KeyValuePairs<String, (any JsonOut)?>) -> Json { .object(.init(of.map(\.key), of.map { $0.value?.json ?? .none })) }
extension Json {
    /// With these fields as well; ones that are there already are replaced.
    func with(_ more: Json) -> Json {
        var keys = map.map(\.key), values = map.map(\.value)
        for (k, v) in more.map { if let i = keys.firstIndex(of: k) { values[i] = v } else { keys.append(k); values.append(v) } }
        return .object(.init(keys, values))
    }
}
