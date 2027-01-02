// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// One change, the way it's sent. Without a value the thing is gone.
struct Change: Sendable {
    let k: String, t: Int64, d: String, v: Json?
    init(_ k: String, _ t: Int64, _ d: String, _ v: Json?) { self.k = k; self.t = t; self.d = d; self.v = v }
    init(_ j: Json) { self.init(j["k"].str ?? "", j["t"].long ?? 0, j["d"].str ?? "", j["v"].there) }
    var json: Json { let o = obj(["k": k, "t": t, "d": d]); return v.map { o.with(obj(["v": $0])) } ?? o }
}

/// What changed when, for devices that keep each other up to date. Everything there is has a name ("like/…", "look/Look"), and the last change of
/// each is remembered: when it was, and on which device. Whoever was away gets what came since. Of two changes to the same thing the later one
/// counts, no matter which of them arrives first. The desktop's `ledger.rs` and Android's `Ledger.kt` do the same.
struct Ledger: Sendable {
    /// When (thousandths of a second since 1970), on which device (its place in `who`), the how manieth change that was here, and what it looked
    /// like (0: it's gone). `v`: this device can't use it, but the others can.
    private struct Stamp { var t: Int64, d: Int, s: Int64, h: Int64, v: Json? }
    /// Another one as soon as this ledger began anew: then everybody gets all of it again.
    private(set) var epoch = ""
    private(set) var seq: Int64 = 0
    private var clock: Int64 = 0
    private var who = [""]
    private var all: [String: Stamp] = [:]

    /// The things of before there was a ledger have times from here on: older than any real one. (Liked songs keep their order.)
    static let LONG_AGO: Int64 = 1_000_000
    /// After this long, what's gone is forgotten.
    private static let FORGET: Int64 = 180 * 86_400_000
    static var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    init() {}
    init(me: String, epoch: String) { who = [me]; self.epoch = epoch }

    /// (Never earlier than what's known already, even if this clock is behind.)
    private mutating func tick(_ now: Int64) -> Int64 { clock = max(now, clock + 1); return clock }
    /// Settings are never gone, only different.
    private static func stays(_ k: String) -> Bool { k.hasPrefix("look/") || k.hasPrefix("taste/") }

    /// Compares with how everything is now. `first`: it's all from before there was a ledger, and weighs this much against the other device's.
    /// Returns whether anything is different.
    mutating func notice(_ now: [(String, Int64)], _ at: Int64, first: Int64? = nil) -> Bool {
        let before = seq, time = first == nil && now.contains { all[$0.0]?.h != $0.1 } ? tick(at) : clock
        for (n, (k, h)) in now.enumerated() {
            if let s = all[k] {
                if s.h == h { continue }
                // (It wasn't usable here, and now it is: nobody changed it.)
                if s.v != nil { all[k]!.h = h; all[k]!.v = nil; continue }
            }
            seq += 1
            all[k] = Stamp(t: first == nil ? time : k.hasPrefix("like/") ? Ledger.LONG_AGO + Int64(now.count - n) : first!, d: 0, s: seq, h: h, v: nil)
        }
        let here = Set(now.map(\.0)), gone = all.filter { k, s in s.h != 0 && s.v == nil && !Ledger.stays(k) && !here.contains(k) }.map(\.key)
        if !gone.isEmpty { let t = tick(at); for k in gone { seq += 1; all[k] = Stamp(t: t, d: 0, s: seq, h: 0, v: nil) } }
        return seq != before
    }

    private mutating func stamp(_ t: Int64, _ which: (String, Stamp) -> Bool) { for (k, s) in all where which(k, s) { seq += 1; all[k]!.t = t; all[k]!.d = 0; all[k]!.s = seq } }
    /// Everything of these is from this moment, the way it is here.
    mutating func touch(_ at: Int64, _ keys: (String) -> Bool) { let t = tick(at); stamp(t) { k, _ in keys(k) } }
    /// The same for what has no time of its own yet: this device's look goes first when that's turned on here.
    mutating func weigh(_ weight: Int64, _ keys: (String) -> Bool) { stamp(weight) { k, s in s.t < Ledger.LONG_AGO && s.t < weight && keys(k) } }

    func isNews(_ c: Change) -> Bool { guard let s = all[c.k] else { return true }; return c.t > s.t || c.t == s.t && c.d > who[s.d] }

    /// It was taken over, and this is what it looks like here now (0: it's gone; nil: it can't be used here).
    mutating func take(_ c: Change, _ h: Int64?) {
        if !who.contains(c.d) { who.append(c.d) }
        clock = max(clock, c.t)
        seq += 1
        all[c.k] = Stamp(t: c.t, d: who.firstIndex(of: c.d)!, s: seq, h: h ?? (c.v == nil ? 0 : 1), v: h == nil ? c.v : nil)
    }

    struct News: Sendable { let s: Int64, c: Change, gone: Bool }
    /// What came after the change with this number, oldest first. (The value is only in it if it's just passed on.)
    func since(_ n: Int64, look: Bool) -> [News] {
        all.filter { k, s in s.s > n && k.hasPrefix("look/") == look }.map { k, s in News(s: s.s, c: Change(k, s.t, who[s.d], s.v), gone: s.h == 0) }.sorted { $0.s < $1.s }
    }
    /// What came from others while this device couldn't use it yet: an older Yield passed it on, and now it knows what it is.
    func unused(_ kind: String) -> [String] { all.filter { k, s in s.v != nil && k.hasPrefix(kind) }.keys.map { String($0.dropFirst(kind.count)) } }
    func time(_ k: String) -> Int64 { all[k]?.t ?? 0 }

    var json: Json {
        let keys = Array(all.keys)
        return obj(["epoch": epoch, "seq": seq, "clock": clock, "who": who, "all": Json.object(.init(keys, keys.map { k in let s = all[k]!; return Json.array([.whole(s.t), .whole(Int64(s.d)), .whole(s.s), .whole(s.h)] + (s.v.map { [$0] } ?? [])) }))])
    }
    init(_ j: Json, _ now: Int64) {
        epoch = j["epoch"].str ?? ""
        seq = j["seq"].long ?? 0
        clock = j["clock"].long ?? 0
        let w = j["who"].strings
        if !w.isEmpty { who = w }
        for (k, s) in j["all"].map { all[k] = Stamp(t: s[0].long ?? 0, d: min(max(s[1].int ?? 0, 0), who.count - 1), s: s[2].long ?? 0, h: s[3].long ?? 0, v: s[4].there) }
        all = all.filter { $0.value.h != 0 || $0.value.t + Ledger.FORGET > now }
    }
}
