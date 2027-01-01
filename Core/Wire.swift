// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Foundation

/// Devices that are attached to each other: they find one another by themselves whenever they're in the same network, and stay connected as long as
/// they are. What they say is up to `Sync`. The desktop's `link.rs` and Android's `Wire.kt` do the same, and say what goes over the line. Whoever
/// else listens hears that there's a Yield somewhere, but not whose, nor the same one twice.
final class Wire: @unchecked Sendable {
    /// `at`: where it was the last time ("192.168.0.7:48318").
    struct Peer: Sendable { let pair: Data, at: String; var name: String { Wire.name(of: pair) } }
    enum Event: Sendable { case up(String, String), said(String, Json), down(String) }

    /// A connection: what there is to say waits here.
    private final class Line: @unchecked Sendable {
        let socket: Nearby.Socket, rank: Data, since = Date()
        private let bell = NSCondition()
        private var waiting: [Data] = [], over = false
        init(_ s: Nearby.Socket, _ r: Data) { socket = s; rank = r }
        func say(_ d: Data) { bell.lock(); waiting.append(d); bell.signal(); bell.unlock() }
        func end() { bell.lock(); over = true; bell.signal(); bell.unlock(); shutdown(socket.n, Int32(SHUT_RDWR)) }
        /// The next thing to say; something short if there's nothing for a while. nil: it's over.
        func next() -> Data? {
            bell.lock()
            defer { bell.unlock() }
            let until = Date().addingTimeInterval(20)
            while waiting.isEmpty, !over { if !bell.wait(until: until) { return over ? nil : Data("{\"ping\":1}".utf8) } }
            return over ? nil : waiting.removeFirst()
        }
    }
    private struct State { var peers: [Peer], lines: [String: Line] = [:], dialing = Set<String>(), knocked: [Data] = [], stopped = false }

    static let MOST = 16 << 20
    static func name(of pair: Data) -> String { Seal.text(Seal.sha256(Data("yield pair".utf8), pair).prefix(12)) }

    private let around: @Sendable () -> Nearby.Around, tell: @Sendable (Event) -> Void
    private let all: Guarded<State>, bell = NSCondition()
    private var rung = 0
    private let door: Nearby.Socket?, ears: Guarded<Nearby.Socket?>, port: UInt16, home: UInt16

    init(_ around: @escaping @Sendable () -> Nearby.Around, _ peers: [Peer], _ tell: @escaping @Sendable (Event) -> Void) {
        self.around = around
        self.tell = tell
        all = Guarded(State(peers: peers))
        let a = around()
        home = a.port
        door = try? Nearby.listen(a)
        let way = Nearby.Place(a.any, a.port)
        ears = Guarded(Nearby.calls(way))
        port = door?.port ?? a.port
        go { w in
            guard let d = w.door else { return }
            while !w.stopped { let at = Date(); if let (s, from) = Nearby.next(d, 2) { Wire.thread { w.greet(s, from) } } else { w.rests(since: at) } }
        }
        go { w in
            while !w.stopped {
                // (The connection before this one may still have them for a moment.)
                guard let e = w.ears.value else { Thread.sleep(forTimeInterval: 0.3); w.ears.value = Nearby.calls(way); continue }
                let at = Date()
                if e.ready(2), !w.read(e) { w.rests(since: at) }
            }
        }
        go { $0.call() }
    }
    /// The phone took its sockets away while the app slept: nobody gets in any more, and it has to begin anew.
    private let broken = Guarded(0)
    var isBroken: Bool { broken.value > 2 }
    /// There was nothing, and it said so at once: that's no waiting, but a socket that's gone. (Asked again and again it would only cost battery.)
    private func rests(since: Date) { if Date().timeIntervalSince(since) < 0.5 { broken.with { $0 += 1 }; Thread.sleep(forTimeInterval: 1) } }
    private static func thread(_ act: @escaping @Sendable () -> Void) { let t = Thread { act() }; t.name = "sync"; t.stackSize = 512 << 10; t.start() }
    private func go(_ act: @escaping @Sendable (Wire) -> Void) { Wire.thread { act(self) } }
    private var stopped: Bool { all.with { $0.stopped } }

    func stop() { let lines = all.with { s -> [Line] in s.stopped = true; let l = Array(s.lines.values); s.lines = [:]; return l }; lines.forEach { $0.end() }; nudge() }
    func set(_ peers: [Peer]) {
        let names = Set(peers.map(\.name))
        all.with { s -> [Line] in s.peers = peers; return s.lines.filter { !names.contains($0.key) }.map(\.value) }.forEach { $0.end() }
        nudge()
    }
    /// Looks for everybody again at once: the network is another one, or somebody opened the app.
    func nudge() { bell.lock(); rung += 1; bell.broadcast(); bell.unlock() }
    @discardableResult func say(_ to: String, _ j: Json) -> Bool { guard let l = all.with({ $0.lines[to] }) else { return false }; l.say(j.data); return true }

    private var missing: [Peer] { all.with { s in s.peers.filter { s.lines[$0.name] == nil } } }
    private func tag(_ p: Peer, _ n: Data, _ port: UInt16) -> Data { Seal.tag(p.pair, Data("here".utf8), n, Data([UInt8(port >> 8), UInt8(port & 255)])).prefix(9) }

    /// The call for the ones that are missing.
    func shout(_ answer: Bool) -> [UInt8]? {
        let n = Seal.random(12), tags = missing.prefix(20).map { Seal.text(Data(tag($0, n, port))) }
        return tags.isEmpty ? nil : [UInt8](obj(["yield-sync": 1, "n": Seal.text(n), "p": Int(port), "t": tags, "answer": answer]).data)
    }
    private func send(_ s: Nearby.Socket, _ b: [UInt8], _ to: Nearby.Place) { _ = s.with(to) { sendto(s.n, b, b.count, Nearby.QUIET, $0, $1) } }

    /// Calls out for whoever is missing: often at first, and then once a minute. (An app with a free Apple ID may not call to everybody at once: it
    /// knocks at every address of the network, one after the other.)
    private func call() {
        var round = 0
        bell.lock(); var seen = rung; bell.unlock()
        while !stopped {
            let missing = missing
            if !missing.isEmpty, let b = shout(false) {
                for h in around().homes {
                    guard let s = Nearby.calls(Nearby.Place(h.home, 0)) else { continue }
                    for t in h.all { send(s, b, t) }
                    for (n, t) in h.each.enumerated() { send(s, b, t); if n % 16 == 15 { Thread.sleep(forTimeInterval: 0.02) } }
                    // (Who can't be called back asks to be called, at the place this came from.)
                    let until = Date().addingTimeInterval(0.5)
                    while Date() < until { if s.ready(until.timeIntervalSinceNow) { read(s) } }
                }
                for p in missing { if let at = Wire.place(p.at) { _ = dial(p, at) } }
            }
            round += 1
            let waits: [Double] = [1, 2, 4, 8, 15, 30], until = Date().addingTimeInterval(round < waits.count ? waits[round] : 60)
            bell.lock()
            while rung == seen, bell.wait(until: until) {}
            if rung != seen { seen = rung; round = 0 }
            bell.unlock()
        }
    }

    static func place(_ text: String) -> Nearby.Place? {
        let parts = text.split(separator: ":"), host = (parts.first ?? "").split(separator: ".").compactMap { UInt32($0) }
        guard parts.count == 2, host.count == 4, host.allSatisfy({ $0 < 256 }), let port = UInt16(parts[1]) else { return nil }
        return Nearby.Place(host.reduce(0) { $0 << 8 | $1 }, port)
    }
    private static func text(_ p: Nearby.Place) -> String { "\(p.host >> 24).\(p.host >> 16 & 255).\(p.host >> 8 & 255).\(p.host & 255):\(p.port)" }

    /// Everything that came in there. Returns whether there was anything.
    @discardableResult private func read(_ s: Nearby.Socket) -> Bool {
        var room = [UInt8](repeating: 0, count: 1500)
        for n in 0..<64 {
            var a = sockaddr_in(), l = socklen_t(MemoryLayout<sockaddr_in>.size)
            let got = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(s.n, &room, room.count, 0, $0, &l) } }
            if got <= 0 { return n > 0 }
            let from = Nearby.Place(a)
            guard let j = try? Json.parse(Data(room[0..<got])), j["yield-sync"].int == 1, let n = j["n"].str.flatMap(Seal.bytes), let p = j["p"].int, (1...65535).contains(p) else { continue }
            let tags = j["t"].list.prefix(20).compactMap { $0.str.flatMap(Seal.bytes) }
            guard let peer = missing.first(where: { x in let t = Data(tag(x, n, UInt16(p))); return tags.contains { Seal.same($0, t) } }) else { continue }
            let answer = j["answer"].bool == true
            // It can be called, or it's asked to call itself (a firewall may let nobody in there).
            go { w in if !w.dial(peer, Nearby.Place(from.host, UInt16(p))), !answer, let b = w.shout(true), let e = w.ears.value { w.send(e, b, from) } }
        }
        return true
    }

    /// Returns whether they're connected now, or somebody is at it.
    private func dial(_ p: Peer, _ at: Nearby.Place) -> Bool {
        let name = p.name
        if !all.with({ $0.dialing.insert(name).inserted }) { return true }
        defer { all.with { _ = $0.dialing.remove(name) } }
        guard let s = Nearby.connect(at, 2) else { return false }
        return (try? begin(s, p, at)) ?? false
    }

    // MARK: - pieces

    private func ready(_ s: Nearby.Socket) {
        s.quick()
        s.set(Int32(TCP_NODELAY), 1, Int32(IPPROTO_TCP))
        #if canImport(Darwin)
        s.set(SO_NOSIGPIPE, 1)
        #endif
    }
    private static func put(_ s: Nearby.Socket, _ d: Data) throws {
        let b = [UInt8](withUnsafeBytes(of: UInt32(d.count).bigEndian) { Data($0) } + d)
        var at = 0
        while at < b.count {
            let n = b.withUnsafeBytes { Foundation_send(s.n, $0.baseAddress! + at, $0.count - at, Nearby.QUIET) }
            if n > 0 { at += n; continue }
            guard n < 0, errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR, s.ready(10, write: true) else { throw Nearby.Why.gone }
        }
    }
    private static func fill(_ s: Nearby.Socket, _ count: Int, _ patience: Double) throws -> [UInt8] {
        var b = [UInt8](repeating: 0, count: count), at = 0
        while at < count {
            guard s.ready(patience) else { throw Nearby.Why.gone }
            let n = b.withUnsafeMutableBytes { recv(s.n, $0.baseAddress! + at, count - at, 0) }
            if n > 0 { at += n } else if n == 0 || errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR { throw Nearby.Why.gone }
        }
        return b
    }
    private static func get(_ s: Nearby.Socket, _ most: Int, _ patience: Double) throws -> Data {
        let n = try fill(s, 4, patience).reduce(0) { $0 << 8 | Int($1) }
        if n > most { throw Nearby.Why.other }
        return Data(try fill(s, n, 12))
    }
    private static func key(_ j: Json, _ k: String) throws -> Data { guard let s = j[k].str, s.count < 400, let d = Seal.bytes(s) else { throw Nearby.Why.other }; return d }

    // MARK: - getting to know that it's them

    private func begin(_ s: Nearby.Socket, _ p: Peer, _ at: Nearby.Place) throws -> Bool {
        ready(s)
        let mine = Seal.Key(), k = mine.open, n = Seal.random(16)
        all.with { $0.knocked.append(n); if $0.knocked.count > 40 { $0.knocked.removeFirst() } }
        try Wire.put(s, obj(["yield-sync": 1, "n": Seal.text(n), "k": Seal.text(k), "t": Seal.text(Seal.tag(p.pair, Data("hi".utf8), n, k))]).data)
        let j = try Json.parse(Wire.get(s, 4096, 6)), n2 = try Wire.key(j, "n"), k2 = try Wire.key(j, "k")
        guard n2.count == 16, Seal.same(try Wire.key(j, "t"), Seal.tag(p.pair, Data("yes".utf8), n, n2, k, k2)) else { return false }
        let (a, b) = try Seal.agreeAgain(mine, k2, p.pair, first: (k, n), second: (k2, n2))
        return keep(s, p, a, b, Seal.sha256(n, n2), at)
    }

    /// Somebody connected.
    private func greet(_ s: Nearby.Socket, _ from: UInt32) {
        ready(s)
        _ = try? {
            let j = try Json.parse(Wire.get(s, 4096, 6)), n = try Wire.key(j, "n"), k = try Wire.key(j, "k"), t = try Wire.key(j, "t")
            // (Who knocks with something this one said itself is this one.)
            guard n.count == 16, !all.with({ $0.knocked.contains(n) }), let p = all.with({ s in s.peers.first { Seal.same(t, Seal.tag($0.pair, Data("hi".utf8), n, k)) } }) else { return }
            let mine = Seal.Key(), k2 = mine.open, n2 = Seal.random(16)
            try Wire.put(s, obj(["n": Seal.text(n2), "k": Seal.text(k2), "t": Seal.text(Seal.tag(p.pair, Data("yes".utf8), n, n2, k, k2))]).data)
            let (theirs, ours) = try Seal.agreeAgain(mine, k, p.pair, first: (k, n), second: (k2, n2))
            _ = keep(s, p, ours, theirs, Seal.sha256(n, n2), around().homes.first?.each.first.flatMap { $0.host == 0x7F00_0001 ? $0 : nil } ?? Nearby.Place(from, home))
        }()
    }

    /// They know each other: from now on one thread says what there is to say, and another one listens.
    private func keep(_ s: Nearby.Socket, _ p: Peer, _ mine: Seal, _ theirs: Seal, _ rank: Data, _ at: Nearby.Place) -> Bool {
        let line = Line(s, rank), name = p.name
        var old: Line?
        let stays = all.with { st -> Bool in
            // Both may have called at once. Each of them keeps the same one of the two.
            // (Or it was let go of while they shook hands.)
            if st.stopped || !st.peers.contains(where: { $0.name == name }) { return false }
            if let l = st.lines[name], Date().timeIntervalSince(l.since) < 4, rank.lexicographicallyPrecedes(l.rank) { return false }
            old = st.lines.updateValue(line, forKey: name)
            return true
        }
        if !stays { return false }
        old?.end()
        tell(.up(name, Wire.text(at)))
        final class Seals: @unchecked Sendable { let a: Seal, b: Seal; init(_ a: Seal, _ b: Seal) { self.a = a; self.b = b } }
        let seals = Seals(mine, theirs)
        Wire.thread {
            while let d = line.next() { do { try Wire.put(line.socket, seals.a.close(d)) } catch { break } }
            line.end()
        }
        go { w in
            while !w.stopped {
                guard let d = try? Wire.get(line.socket, Wire.MOST, 50), let o = try? seals.b.open(d), let j = try? Json.parse(o) else { break }
                if j["ping"].isNull { w.tell(.said(name, j)) }
            }
            line.end()
            let mine = w.all.with { st -> Bool in if st.lines[name] === line { st.lines[name] = nil; return !st.stopped }; return false }
            if mine { w.tell(.down(name)); w.nudge() }
        }
        return true
    }
}
/// (The one that's in the class has the same name as the system's.)
private func Foundation_send(_ n: Int32, _ b: UnsafeRawPointer, _ many: Int, _ how: Int32) -> Int { send(n, b, many, how) }
