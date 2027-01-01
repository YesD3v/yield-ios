// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

@testable import Core
import Foundation
import Testing

/// Devices that keep each other alike: what changed when, how they find each other, and what skips say.
@Suite(.serialized) struct SyncTests {
    private struct One {
        var has: [String: String], ledger: Ledger
        init(_ name: String, _ has: [String: String], weight: Int64) { self.has = has; ledger = Ledger(me: name, epoch: name); _ = ledger.notice(now, 0, first: weight) }
        static func mark(_ s: String) -> Int64 { s.utf8.reduce(Int64(7)) { $0 &* 31 &+ Int64($1) } | 1 }
        var now: [(String, Int64)] { has.sorted { $0.key < $1.key }.map { ($0.key, One.mark($0.value)) } }
        mutating func set(_ k: String, _ v: String?, _ at: Int64) { has[k] = v; _ = ledger.notice(now, at) }
        mutating func get(_ from: One, _ since: Int64) {
            for look in [false, true] {
                for n in from.ledger.since(since, look: look) {
                    let c = Change(n.c.k, n.c.t, n.c.d, n.gone ? nil : n.c.v ?? from.has[n.c.k].map { Json.text($0) })
                    if !ledger.isNews(c) { continue }
                    has[c.k] = c.v?.str
                    ledger.take(c, has[c.k].map(One.mark) ?? 0)
                }
            }
        }
    }

    @Test func theLaterChangeCountsWhoeverWasAway() throws {
        var a = One("a", ["look/Look": "glass", "like/1": "x"], weight: 2), b = One("b", ["look/Look": "halftone", "like/2": "x"], weight: 1)
        b.get(a, 0); a.get(b, 0)
        #expect(a.has == b.has && a.has["look/Look"] == "glass") // (the one that asked has its look on both)
        let (sa, sb) = (a.ledger.seq, b.ledger.seq), noon: Int64 = 1_798_632_180_000
        b.set("look/Look", "halftone", noon - 1)
        a.set("look/Look", "halftone", noon); b.set("look/Look", "glass", noon + 7 * 3_600_000)
        a.set("like/1", nil, noon); b.set("like/9", "x", noon)
        b.get(a, sa); a.get(b, sb)
        #expect(a.has == b.has && a.has["look/Look"] == "glass" && a.has.keys.sorted() == ["like/2", "like/9", "look/Look"])
        let n = (a.ledger.seq, b.ledger.seq)
        a.get(b, sb); b.get(a, sa)
        #expect(!a.ledger.notice(a.now, noon * 2) && n == (a.ledger.seq, b.ledger.seq))
        // It comes back from its file the same.
        var back = Ledger(try Json.parse(a.ledger.json.data), noon)
        #expect(!back.notice(a.now, noon * 2) && back.time("like/9") == a.ledger.time("like/9") && back.epoch == "a")
    }

    @Test func whatCantBeUsedIsPassedOn() throws {
        var l = Ledger(me: "phone", epoch: "p")
        l.take(Change("look/BarSize", 9_000_000, "pc", .number(120)), nil)
        #expect(!l.notice([], 99_000_000) && l.since(0, look: true).first?.c.v?.num == 120)
        #expect(Ledger(try Json.parse(l.json.data), 0).since(0, look: true).first?.c.v?.num == 120)
    }

    private final class Heard: @unchecked Sendable {
        let all = Guarded<[Wire.Event]>([])
        func next(_ seconds: Double) -> Wire.Event? {
            let until = Date().addingTimeInterval(seconds)
            while Date() < until { if let e = all.with({ $0.isEmpty ? nil : $0.removeFirst() }) { return e }; Thread.sleep(forTimeInterval: 0.01) }
            return nil
        }
        func up(_ s: Double) -> String? { if case .up(let n, _)? = next(s) { return n }; return nil }
    }
    private func one(_ port: UInt16, _ other: UInt16, _ key: Data, _ h: Heard) -> Wire { Wire({ Nearby.Around.here(port, other) }, [Wire.Peer(pair: key, at: "")]) { e in h.all.with { $0.append(e) } } }

    @Test func theyFindEachOtherAndComeBack() {
        let key = Seal.random(32), a = Heard(), b = Heard(), x = one(48541, 48542, key, a)
        var y = one(48542, 48541, key, b)
        let name = Wire.name(of: key)
        #expect(a.up(8) == name && b.up(8) == name)
        Thread.sleep(forTimeInterval: 0.3)
        let long = String(repeating: "x", count: 300_000)
        for n in 0..<10 { #expect(x.say(name, obj(["n": n, "long": long]))) }
        for n in 0..<10 {
            var got: Int?
            while got == nil, let e = b.next(5) { if case .said(_, let j) = e { got = j["n"].int; #expect(j["long"].str?.count == 300_000) } }
            #expect(got == n)
        }
        y.stop()
        var down = false
        while !down, let e = a.next(5) { if case .down = e { down = true } }
        #expect(down)
        y = one(48542, 48541, key, b)
        #expect(a.up(12) == name)
        // Both begin anew at once, before the ones before them have let go of their ports.
        var x2 = x
        for _ in 0..<2 { x2.stop(); y.stop(); x2 = one(48541, 48542, key, a); y = one(48542, 48541, key, b) }
        a.all.value = []; b.all.value = []
        #expect(x2.say(name, obj(["still": 1])) || a.up(12) == name)
        x2.stop(); y.stop()
        // Somebody with another key hears nothing, and nobody finds themself.
        let c = Heard(), p = one(48543, 48544, key, c), q = one(48544, 48543, Seal.random(32), c), r = one(48545, 48545, key, c)
        #expect(c.next(3) == nil)
        p.stop(); q.stop(); r.stop()
    }

    private func heard(_ who: String, _ what: String, _ secs: Double, _ days: Double = 0) -> Listen { Listen(key: "\(who)|\(what)".lowercased(), title: what, artist: who, at: Store.at(Date().addingTimeInterval(-days * 86_400)), fraction: secs / 200, seconds: secs) }

    @Test func skipsSayWhatSomebodyDoesntLike() {
        func of(_ all: [Listen]) -> Habits { Habits.learn(all, [], [:]) }
        func song(_ who: String, _ what: String) -> Track { Track(title: what, artist: who) }
        let twice = of([heard("A", "One", 9), heard("B", "Two", 12), heard("A", "Other", 200, 1), heard("A", "One", 11, 2)])
        #expect(twice.out(song("A", "One (Live)")) && !twice.out(song("B", "Two")) && !twice.out(song("A", "Other")))
        #expect(!of([heard("A", "One", 9, 60), heard("A", "One", 9, 61)]).out(song("A", "One")))
        // One artist all day, and a few of their songs skipped.
        var all: [Listen] = []
        for n in 0..<60 { if n % 7 == 0 { all.append(heard("Ye", "Skip \(n / 7 % 4)", 8)) }; all.append(heard("Ye", "Song \(n % 20)", 200, Double(n / 6))) }
        let ye = of(all)
        #expect(ye.artist("Ye") == 1 && ye.out(song("Ye", "Skip 1")) && !ye.out(song("Ye", "A new one")))
        // An artist whose songs are all skipped goes, and can come back.
        let no = (0..<5).flatMap { [heard("No", "Song \($0)", 15, 1), heard("Yes", "Good", 200, 1)] }
        #expect(of(no).out(song("No", "Never heard")) && of(no).artist("yes") == 1 && of(no).list.map(\.name) == ["No"])
        #expect(Habits.learn(no, [], ["no": Store.now()]).artist("no") == 1)
    }
}
