// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Foundation

/// (Nearby has a `send` of its own.)
private func push(_ n: Int32, _ b: UnsafeRawPointer, _ many: Int, _ how: Int32) -> Int { send(n, b, many, how) }

/// Another device of yours in the same Wi-Fi: finding it, and handing everything over to it. The desktop's `nearby.rs` and Android's `Nearby.kt`
/// do the same, and say what the two tell each other. Nothing listens unless somebody has that page open.
///
/// One thing is different here: an app that's put onto an iPhone with a free Apple ID may neither call out to everybody in the Wi-Fi nor hear
/// such a call. So it knocks at every address of the network, one after the other. Whoever waits there answers it like any other call.
enum Nearby {
    static let PORT: UInt16 = 48317
    /// Where devices that are attached to each other meet (`Wire`), and where they get to know each other first. (Two ports, so a third one can be
    /// added while the first two are connected.)
    static let SYNC: UInt16 = 48318, ATTACH: UInt16 = 48319
    /// The largest package that's taken, and the largest piece of one. What's said before anything is agreed on is short.
    static let MOST = 64 << 20
    private static let PIECE = 64 << 10, SHORT = 4 << 10
    /// How long an answer may take that a program gives, and one that a person gives, in seconds.
    private static let SOON = 12.0, PATIENT = 300.0

    /// `system`: "windows", "linux", "android" or "ios".
    struct Who: Hashable, Sendable { var name = "", system = "" }
    /// `from`: whose it is, when it's about attaching devices. Two phones can have the same name.
    struct Device: Hashable, Sendable, Identifiable { let who: Who, id: String, at: Place, from: String }

    enum Event: Sendable {
        /// These wait for it.
        case found([Device])
        /// Somebody is there, and this is the number both show. For the one that receives: what the other one has.
        case met(Who, number: String, about: Json)
        /// The other one said yes.
        case allowed
        case part(Double)
        case got(Data)
        case sent
        case failed(Why)
    }
    /// The other one said no; it can't be reached or went away; it speaks another language (one of the two is older); nothing can be opened here.
    enum Why: Error { case no, gone, other, network }

    /// How somebody who began it can have a say in it.
    final class Talk: Sendable {
        private let all = Guarded((stopped: false, pick: Device?.none, answer: Bool?.none))
        func stop() { all.with { $0.stopped = true } }
        func pick(_ d: Device) { all.with { $0.pick = d } }
        func answer(_ yes: Bool) { all.with { $0.answer = yes } }
        fileprivate var stopped: Bool { all.value.stopped }
        fileprivate func picked() -> Device? { all.with { let d = $0.pick; $0.pick = nil; return d } }
        fileprivate func answered() -> Bool? { all.with { let a = $0.answer; $0.answer = nil; return a } }
    }

    // MARK: - addresses

    /// An address in the network, and a port there.
    struct Place: Hashable, Sendable {
        var host: UInt32, port: UInt16
        init(_ host: UInt32, _ port: UInt16) { self.host = host; self.port = port }
        init(_ s: sockaddr_in) { host = UInt32(bigEndian: s.sin_addr.s_addr); port = UInt16(bigEndian: s.sin_port) }
        var raw: sockaddr_in {
            var s = sockaddr_in()
            #if canImport(Darwin)
            s.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            #endif
            s.sin_family = sa_family_t(AF_INET)
            s.sin_addr.s_addr = host.bigEndian
            s.sin_port = port.bigEndian
            return s
        }
    }

    /// Where it calls and listens: this device's own addresses, each with where calls go from there. `any`: nobody else can get in, for tests on one computer.
    struct Around: Sendable {
        var homes: [(home: UInt32, all: [Place], each: [Place])], port: UInt16, any: UInt32
        /// What it's about: "yield-data" hands something over, "yield-attach" makes two devices know each other. And who calls, so nobody finds
        /// themself when they look and wait at once.
        var word = "yield-data", from = ""
        static func real(_ port: UInt16 = PORT) -> Around { Around(homes: networks().map { n in (n.home, [Place(0xFFFF_FFFF, port), Place(n.home | ~n.mask, port)], neighbours(n.home, n.mask).map { Place($0, port) }) }, port: port, any: 0) }
        func attached(_ me: String) -> Around { var a = self; a.word = "yield-attach"; a.from = me; return a }
        /// There's a network to look in.
        var isSomewhere: Bool { !homes.isEmpty }
        static func here(_ port: UInt16, _ other: UInt16) -> Around { Around(homes: [(0x7F00_0001, [], [Place(0x7F00_0001, other)])], port: port, any: 0x7F00_0001) }
    }

    /// Everybody else there can be in a network: all of it, or in a very large one the 254 that are nearest.
    static func neighbours(_ home: UInt32, _ mask: UInt32) -> [UInt32] {
        let m = max(mask, 0xFFFF_FF00), first = home & m, last = first | ~m
        return last - first < 2 ? [] : ((first + 1)..<last).filter { $0 != home }
    }

    /// The networks this phone is in: its Wi-Fi, and the one it makes for others. (A mobile network has nobody to call to.)
    private static func networks() -> [(home: UInt32, mask: UInt32)] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var out: [(home: UInt32, mask: UInt32)] = [], next = list
        func read(_ a: UnsafeMutablePointer<sockaddr>) -> UInt32 { a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { Place($0.pointee).host } }
        while let i = next?.pointee {
            next = i.ifa_next
            let flags = Int(i.ifa_flags)
            guard let a = i.ifa_addr, let m = i.ifa_netmask, a.pointee.sa_family == sa_family_t(AF_INET), flags & Int(IFF_UP) != 0, flags & Int(IFF_LOOPBACK) == 0, flags & Int(IFF_BROADCAST) != 0,
                  !String(cString: i.ifa_name).hasPrefix("pdp_ip") else { continue }
            out.append((read(a), read(m)))
        }
        return out
    }

    // MARK: - sockets

    #if canImport(Darwin)
    private static let STREAM = SOCK_STREAM, DGRAM = SOCK_DGRAM
    static let QUIET: Int32 = 0
    #else
    private static let STREAM = Int32(SOCK_STREAM.rawValue), DGRAM = Int32(SOCK_DGRAM.rawValue)
    static let QUIET = Int32(MSG_NOSIGNAL)
    #endif

    /// Something that's open, and closes by itself.
    final class Socket: @unchecked Sendable {
        let n: Int32
        init?(_ n: Int32) { if n < 0 { return nil }; self.n = n }
        deinit { close(n) }
        func set(_ what: Int32, _ to: Int32, _ level: Int32 = SOL_SOCKET) { var v = to; setsockopt(n, level, what, &v, socklen_t(MemoryLayout<Int32>.size)) }
        /// Nothing waits: whoever reads looks first whether there's something.
        func quick() { _ = fcntl(n, F_SETFL, fcntl(n, F_GETFL) | O_NONBLOCK) }
        func bind(_ at: Place) -> Bool { with(at) { Nearby.take(n, $0, $1) } }
        func with<R>(_ at: Place, _ f: (UnsafePointer<sockaddr>, socklen_t) -> R) -> R {
            var a = at.raw
            return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { f($0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        }
        /// Waits until there's something to read (or to write), for so many seconds at most.
        func ready(_ seconds: Double, write: Bool = false) -> Bool {
            var p = pollfd(fd: n, events: Int16(write ? POLLOUT : POLLIN), revents: 0)
            return poll(&p, 1, Int32(max(seconds, 0) * 1000)) > 0
        }
        var port: UInt16 {
            var a = sockaddr_in(), l = socklen_t(MemoryLayout<sockaddr_in>.size)
            _ = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(n, $0, &l) } }
            return Place(a).port
        }
    }
    fileprivate static func take(_ n: Int32, _ a: UnsafePointer<sockaddr>, _ l: socklen_t) -> Bool { bind(n, a, l) == 0 }

    static func calls(_ at: Place) -> Socket? {
        guard let s = Socket(socket(AF_INET, DGRAM, 0)) else { return nil }
        s.quick()
        s.set(SO_BROADCAST, 1)
        return s.bind(at) ? s : nil
    }
    /// Opens the door for the other one to connect. (If the usual port is taken, any will do: it's said where.)
    static func listen(_ a: Around) throws -> Socket {
        func at(_ port: UInt16) -> Socket? {
            guard let s = Socket(socket(AF_INET, STREAM, 0)) else { return nil }
            s.set(SO_REUSEADDR, 1)
            s.quick()
            return s.bind(Place(a.any, port)) && hear(s.n) ? s : nil
        }
        guard let s = at(a.port) ?? at(0) else { throw Why.network }
        return s
    }
    private static func hear(_ n: Int32) -> Bool {
        #if canImport(Darwin)
        return Darwin.listen(n, 4) == 0
        #else
        return Glibc.listen(n, 4) == 0
        #endif
    }
    /// Waits a moment for somebody to come in.
    static func next(_ door: Socket, _ seconds: Double = 0.04) -> (Socket, UInt32)? {
        guard door.ready(seconds) else { return nil }
        var a = sockaddr_in(), l = socklen_t(MemoryLayout<sockaddr_in>.size)
        let n = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { accept(door.n, $0, &l) } }
        return Socket(n).map { ($0, Place(a).host) }
    }
    static func connect(_ to: Place, _ seconds: Double) -> Socket? {
        guard let s = Socket(socket(AF_INET, STREAM, 0)) else { return nil }
        s.quick()
        let r = s.with(to) { a, l -> Int32 in
            #if canImport(Darwin)
            return Darwin.connect(s.n, a, l)
            #else
            return Glibc.connect(s.n, a, l)
            #endif
        }
        if r == 0 { return s }
        guard errno == EINPROGRESS, s.ready(seconds, write: true) else { return nil }
        var e: Int32 = 0, l = socklen_t(MemoryLayout<Int32>.size)
        return getsockopt(s.n, SOL_SOCKET, SO_ERROR, &e, &l) == 0 && e == 0 ? s : nil
    }

    // MARK: - finding each other

    /// Somebody's name, without what could play tricks on the screen.
    static func plain(_ name: String) -> String {
        let bad: (Unicode.Scalar) -> Bool = { u in let v = u.value; return v < 32 || (0x7F...0x9F).contains(v) || (0x200B...0x200F).contains(v) || (0x202A...0x202E).contains(v) || (0x2060...0x2069).contains(v) }
        var o = String.UnicodeScalarView()
        for u in name.unicodeScalars where !bad(u) { o.append(u) }
        return String(String(o).prefix(40)).trimmed.some ?? "?"
    }
    private static func who(_ j: Json) -> Who { Who(name: plain(j["name"].str ?? ""), system: String((j["system"].str ?? "").filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }.prefix(12))) }

    private final class Finder {
        let id = Seal.text(Seal.random(9)), me: Who, sends: Bool, port: UInt16, word: String, from: String
        /// Everybody's calls come in at the door. The answers to a call come back to where it was called from.
        private var door: Socket?
        private let way: Place?, calls: [(Socket, all: [Place], each: [Place])]
        private var seen: [(id: String, device: Device, at: Date, from: Place, by: Int)] = [], last = Date.distantPast
        /// Where it's knocking right now, and when it began at the first address.
        private var knocking = 0, round = Date.distantPast

        init(_ a: Around, _ me: Who, _ sends: Bool, _ port: UInt16) {
            self.me = me; self.sends = sends; self.port = port; word = a.word; from = a.from
            // (When this phone looks and waits at once, the one that waits needs the door. For the other one the answers are enough.)
            way = sends && !a.from.isEmpty ? nil : Place(a.any, a.port)
            door = way.flatMap(Nearby.calls)
            calls = a.homes.compactMap { h in Nearby.calls(Place(h.home, 0)).map { ($0, h.all, h.each) } }
        }

        /// `answer`: to somebody who called; that isn't answered again. `call`: that one should connect here itself.
        private func text(_ answer: Bool, _ call: String?) -> [UInt8] {
            var j = Json.object(.init([word], [.whole(1)])).with(obj(["from": from, "id": id, "name": me.name, "system": me.system, "role": sends ? "send" : "receive", "port": Int(port)]))
            if answer { j = j.with(obj(["answer": true])) }
            if let call { j = j.with(obj(["call": call])) }
            return [UInt8](j.data)
        }
        private func send(_ s: Socket, _ b: [UInt8], _ to: Place) { _ = s.with(to) { sendto(s.n, b, b.count, Nearby.QUIET, $0, $1) } }

        /// Calls out if it's time to, and looks who else does. Returns whether there's a change, and who asks to be called.
        func look(_ wanted: String?) -> (news: Bool, call: Place?) {
            let now = Date()
            if now.timeIntervalSince(last) >= 1 {
                last = now
                // (Whoever looked here a moment ago may still have had it. Without it nobody finds this phone.)
                if door == nil, let way { door = Nearby.calls(way) }
                let b = text(false, wanted)
                for (s, all, _) in calls { for t in all { send(s, b, t) } }
                // Whoever was heard of already is told directly: they forget about it otherwise.
                for d in seen { if let s = calls[safe: d.by]?.0 ?? calls.first?.0 { send(s, b, d.from) } }
            }
            // A few doors at a time, and all of them again every other second.
            let most = calls.map { $0.each.count }.max() ?? 0
            if knocking >= most, now.timeIntervalSince(round) >= 2 { knocking = 0; round = now }
            if knocking < most {
                let b = text(false, wanted)
                for (s, _, each) in calls { for i in knocking..<min(knocking + 16, each.count) { send(s, b, each[i]) } }
                knocking += 16
            }
            var news = false, call: Place?
            var room = [UInt8](repeating: 0, count: 1500)
            for (n, s) in (calls.map { Optional($0.0) } + [door]).enumerated() {
                guard let s else { continue }
                for _ in 0..<64 {
                    var a = sockaddr_in(), l = socklen_t(MemoryLayout<sockaddr_in>.size)
                    let got = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(s.n, &room, room.count, 0, $0, &l) } }
                    if got <= 0 { break }
                    guard let j = try? Json.parse(Data(room[0..<got])), j[word].num != nil, from.isEmpty || j["from"].str != from, let other = j["id"].str, !other.isEmpty, other.count <= 32, other != id,
                          let p = j["port"].int, (1...65535).contains(p), let role = j["role"].str, (role == "send") != sends else { continue } // (or somebody who wants the same)
                    let from = Place(a), at = Place(from.host, UInt16(p))
                    if j["answer"].bool != true { send(s, text(true, wanted), from) }
                    if !sends, j["call"].str == id { call = at }
                    let d = Device(who: Nearby.who(j), id: other, at: at, from: j["from"].str ?? "")
                    if let i = seen.firstIndex(where: { $0.id == other }) { news = news || seen[i].device != d; seen[i] = (other, d, now, from, n) }
                    else if seen.count < 20 { news = true; seen.append((other, d, now, from, n)) }
                }
            }
            let had = seen.count
            seen.removeAll { now.timeIntervalSince($0.at) > 5 }
            return (news || seen.count != had, call)
        }
        var found: [Device] { seen.map { $0.device } }
    }

    // MARK: - pieces

    /// Each piece has its length in front: four bytes, the largest first.
    private final class Line {
        let socket: Socket, talk: Talk
        init(_ s: Socket, _ t: Talk) {
            socket = s; talk = t
            s.quick()
            s.set(Int32(TCP_NODELAY), 1, Int32(IPPROTO_TCP))
            #if canImport(Darwin)
            s.set(SO_NOSIGPIPE, 1)
            #endif
        }

        func put(_ d: Data) throws {
            let b = [UInt8](withUnsafeBytes(of: UInt32(d.count).bigEndian) { Data($0) } + d)
            var at = 0, until = Date().addingTimeInterval(Nearby.SOON)
            while at < b.count {
                if talk.stopped || Date() > until { throw Why.gone }
                let n = b.withUnsafeBytes { push(socket.n, $0.baseAddress! + at, $0.count - at, Nearby.QUIET) }
                if n > 0 { at += n; until = Date().addingTimeInterval(Nearby.SOON); continue }
                guard n < 0, errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR else { throw Why.gone }
                _ = socket.ready(0.25, write: true)
            }
        }
        private func fill(_ count: Int, _ within: Double) throws -> [UInt8] {
            let until = Date().addingTimeInterval(within)
            var b = [UInt8](repeating: 0, count: count), at = 0
            while at < count {
                if talk.stopped || Date() > until { throw Why.gone }
                guard socket.ready(0.25) else { continue }
                let n = b.withUnsafeMutableBytes { recv(socket.n, $0.baseAddress! + at, count - at, 0) }
                if n > 0 { at += n } else if n == 0 || errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR { throw Why.gone }
            }
            return b
        }
        func get(_ most: Int, _ within: Double) throws -> Data {
            let n = try fill(4, within).reduce(0) { $0 << 8 | Int($1) }
            if n > most { throw Why.other }
            return Data(try fill(n, Nearby.SOON))
        }
        func say(_ j: Json, _ s: Seal? = nil) throws { try put(s.map { try sealed($0, j.data) } ?? j.data) }
        func sealed(_ s: Seal, _ d: Data) throws -> Data { do { return try s.close(d) } catch { throw Why.other } }
        func opened(_ s: Seal, _ d: Data) throws -> Data { do { return try s.open(d) } catch { throw Why.other } }
        func hear() throws -> Json { try read(get(Nearby.SHORT, Nearby.SOON)) }
        func hear(_ s: Seal, _ within: Double) throws -> Json { try read(opened(s, get(Nearby.SHORT * 4, within))) }
        private func read(_ d: Data) throws -> Json { do { return try Json.parse(d) } catch { throw Why.other } }

        /// Whether the other one is still there, while somebody here thinks about it. (It has nothing to say then.)
        var there: Bool {
            guard socket.ready(0) else { return true }
            var b: UInt8 = 0
            let n = recv(socket.n, &b, 1, Int32(MSG_PEEK))
            return n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR)
        }
    }
    private static func key(_ j: Json, _ k: String) throws -> Data { guard let s = j[k].str, s.count < 400, let d = Seal.bytes(s) else { throw Why.other }; return d }

    private static func run(_ tell: @escaping @Sendable (Event) -> Void, _ work: @escaping @Sendable (Talk) throws -> Event?) -> Talk {
        let talk = Talk()
        let t = Thread {
            var e: Event?
            do { e = try work(talk) } catch { e = .failed(error as? Why ?? .other) }
            if let e { if case .failed = e, talk.stopped { return }; tell(e) }
        }
        t.name = "nearby"
        t.stackSize = 1 << 20
        t.start()
        return talk
    }

    // MARK: - the one that sends

    /// Looks for devices that wait, and sends the package to the one that's picked. `about` is what's in it.
    static func send(_ around: Around, _ me: Who, _ about: Json, _ pack: Data, _ tell: @escaping @Sendable (Event) -> Void) -> Talk {
        run(tell) { talk in
            let (s, to) = try reach(around, me, talk, tell)
            try handOver(Line(s, talk), around.word, talk, me, to, about, pack, tell)
            return .sent
        }
    }

    /// Finds them, waits for one to be picked, and gets to it: by connecting there, or by having it connect here.
    private static func reach(_ around: Around, _ me: Who, _ talk: Talk, _ tell: @escaping @Sendable (Event) -> Void) throws -> (Socket, Who) {
        let door = try listen(around), finder = Finder(around, me, true, door.port)
        /// What became of connecting there.
        final class Came: @unchecked Sendable { let s = Guarded<Socket?>(nil) }
        let came = Came()
        var picked: Device?, since = Date()
        while true {
            if talk.stopped { throw Why.gone }
            let news = finder.look(picked?.id).news
            if let d = picked {
                if Date().timeIntervalSince(since) > 9 { throw Why.gone }
                if let s = came.s.with({ let s = $0; $0 = nil; return s }) { return (s, d.who) }
            } else {
                if news { tell(.found(finder.found)) }
                if let d = talk.picked() {
                    picked = d
                    since = Date()
                    Thread.detachNewThread { if let s = connect(d.at, 6) { came.s.value = s } }
                }
            }
            // (Only the one that was picked.)
            if let (s, from) = next(door), let d = picked, from == d.at.host { return (s, d.who) }
        }
    }

    private static func handOver(_ line: Line, _ word: String, _ talk: Talk, _ me: Who, _ to: Who, _ about: Json, _ pack: Data, _ tell: (Event) -> Void) throws {
        let mine = Seal.Key(), open = mine.open, nonce = Seal.random(16)
        try line.say(Nearby.one(word).with(obj(["name": me.name, "system": me.system, "promise": Seal.text(Seal.promise(open, nonce))])))
        let j = try line.hear()
        guard j[word].int == 1 else { throw Why.other }
        let theirs = try key(j, "key"), their = try key(j, "nonce")
        try line.say(obj(["key": Seal.text(open), "nonce": Seal.text(nonce)]))
        guard let a = try? Seal.agree(mine, theirs, first: (open, nonce), second: (theirs, their)) else { throw Why.other }
        try line.say(obj(["about": about, "size": pack.count]), a.first)
        tell(.met(Who(name: who(j).name, system: to.system), number: a.number, about: .none))
        guard try line.hear(a.second, PATIENT)["yes"].bool == true else { throw Why.no }
        tell(.allowed)
        var said = Date(), at = 0
        while at < pack.count {
            if talk.stopped { throw Why.gone }
            let end = min(at + PIECE, pack.count)
            try line.put(line.sealed(a.first, pack.subdata(in: at..<end)))
            at = end
            if Date().timeIntervalSince(said) > 0.06 { said = Date(); tell(.part(Double(end) / Double(pack.count))) }
        }
        guard try line.hear(a.second, 60)["got"].int == pack.count else { throw Why.other }
    }

    // MARK: - the one that receives

    /// Waits for somebody who has something to send, asks (`met`), and takes it if the answer is yes.
    static func receive(_ around: Around, _ me: Who, _ tell: @escaping @Sendable (Event) -> Void) -> Talk {
        run(tell) { talk in
            let door = try listen(around), finder = Finder(around, me, false, door.port)
            // (Whoever connects and then says nothing sensible doesn't end the waiting; nor does somebody who's told no.)
            var called: (Place, Date)?
            while !talk.stopped {
                let call = finder.look(nil).call
                var s = next(door)?.0
                if s == nil, let call, called.map({ $0.0 != call || Date().timeIntervalSince($0.1) > 10 }) ?? true { called = (call, Date()); s = connect(call, 3) }
                if let s, let got = try take(Line(s, talk), around.word, talk, me, tell) { return .got(got) }
            }
            return nil
        }
    }

    private static func one(_ word: String) -> Json { .object(.init([word], [.whole(1)])) }
    /// nil: it came to nothing before anybody was asked, or the answer was no.
    private static func take(_ line: Line, _ word: String, _ talk: Talk, _ me: Who, _ tell: (Event) -> Void) throws -> Data? {
        func begin() throws -> (Who, Seal.Agreed, Int, Json)? {
            let j = try line.hear(), promise = try key(j, "promise"), mine = Seal.Key(), open = mine.open, nonce = Seal.random(16)
            try line.say(Nearby.one(word).with(obj(["name": me.name, "system": me.system, "key": Seal.text(open), "nonce": Seal.text(nonce)])))
            guard j[word].int == 1 else { return nil } // (a newer one: it's been told which one this is)
            let k = try line.hear(), theirs = try key(k, "key"), their = try key(k, "nonce")
            guard Seal.same(Seal.promise(theirs, their), promise) else { return nil } // that's not the key it said it would be
            let a = try Seal.agree(mine, theirs, first: (theirs, their), second: (open, nonce)), what = try line.hear(a.first, SOON)
            guard let size = what["size"].int, (0...MOST).contains(size) else { return nil }
            return (who(j), a, size, what["about"])
        }
        guard let (from, a, size, about) = (try? begin()) ?? nil else { return nil }
        _ = talk.answered()
        tell(.met(from, number: a.number, about: about))
        // Somebody has to say yes.
        let until = Date().addingTimeInterval(PATIENT)
        var yes: Bool?
        while yes == nil {
            yes = talk.answered()
            if yes != nil { break }
            if talk.stopped || Date() > until || !line.there { throw Why.gone }
            Thread.sleep(forTimeInterval: 0.1)
        }
        try line.say(obj(["yes": yes!]), a.second)
        if yes != true { return nil }
        // (Only as much room as really comes: a size is quickly said.)
        var out = Data(), said = Date()
        out.reserveCapacity(min(size, 4 << 20))
        while out.count < size {
            let piece = try line.opened(a.first, line.get(PIECE + 64, SOON))
            if piece.isEmpty || out.count + piece.count > size { throw Why.other }
            out.append(piece)
            if Date().timeIntervalSince(said) > 0.06 { said = Date(); tell(.part(Double(out.count) / Double(size))) }
        }
        try line.say(obj(["got": out.count]), a.second)
        return out
    }
}
