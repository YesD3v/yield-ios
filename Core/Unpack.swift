// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// There's nothing more in the file.
struct TheEnd: Error {}

/// A song's bytes. Reading waits for what hasn't arrived yet, so it's for the thread that makes the sound.
final class Bytes {
    private let fd: Int32
    private let coming: SongFile?
    private let stop: () -> Bool
    let length: Int64
    private var buffer = [UInt8](repeating: 0, count: 1 << 16)
    private var from: Int64 = 0, have: Int64 = 0
    /// Where it's read next.
    private(set) var at: Int64 = 0

    init(_ s: Source, stop: @escaping () -> Bool = { false }) throws {
        let u: URL
        switch s { case .whole(let f): u = f; coming = nil; case .coming(let c): u = c.file; coming = c }
        self.stop = stop
        fd = open(u.path, O_RDONLY)
        guard fd >= 0 else { length = 0; throw other("the file isn't there any more") }
        length = coming?.length ?? Int64(lseek(fd, 0, SEEK_END))
    }
    deinit { if fd >= 0 { close(fd) } }

    /// Gets what's there from `at` on, at least one byte.
    private func fill() throws {
        if at >= length { throw TheEnd() }
        var want = Int64(buffer.count)
        if let coming { let n = try coming.waitFor(at, stop); if n < 0 { throw TheEnd() }; want = min(want, n) }
        let n = buffer.withUnsafeMutableBytes { pread(fd, $0.baseAddress, Int(want), off_t(at)) }
        if n <= 0 { throw TheEnd() }
        from = at
        have = Int64(n)
    }

    func go(_ to: Int64) { at = max(to, 0) }
    func skip(_ n: Int64) { at += max(n, 0) }
    func byte() throws -> UInt8 {
        if at < from || at >= from + have { try fill() }
        defer { at += 1 }
        return buffer[Int(at - from)]
    }
    func take(_ n: Int) throws -> [UInt8] {
        guard n >= 0, Int64(n) <= length - at else { throw TheEnd() }
        var out: [UInt8] = []
        out.reserveCapacity(n)
        while out.count < n {
            if at < from || at >= from + have { try fill() }
            let i = Int(at - from), k = min(n - out.count, Int(have) - i)
            out.append(contentsOf: buffer[i..<(i + k)])
            at += Int64(k)
        }
        return out
    }
    /// A number of this many bytes, the biggest first.
    func number(_ n: Int) throws -> UInt64 { var v: UInt64 = 0; for _ in 0..<n { v = v << 8 | UInt64(try byte()) }; return v }
}

/// A piece of sound as it's stored: what a decoder takes at once.
struct Packet {
    var data: [UInt8]
    /// Where it starts, in seconds from the file's first sound.
    var time: Double
    /// Samples at its end that aren't part of the song.
    var cut = 0
}

/// Takes a file apart into its packets.
protocol Unpacker: AnyObject {
    var form: SoundForm { get }
    /// How long the song is; 0 when the file doesn't say.
    var seconds: Double { get }
    /// The next one, or nil when there are no more.
    func next() throws -> Packet?
    /// On to the packet at this time, or one before it.
    func seek(_ to: Double) throws
}

/// What the sound in a file is.
struct SoundForm: Equatable {
    var name = ""
    var rate = 48000.0, channels = 2, perPacket = 960
    /// What the decoder has to know beforehand.
    var cookie: [UInt8] = []
    /// Sound before the song starts, in seconds: decoded, not played.
    var lead = 0.0
    /// AAC with the upper half added by the decoder.
    var wide = false
}

private func whole(_ d: ArraySlice<UInt8>) -> UInt64 { d.reduce(0) { $0 << 8 | UInt64($1) } }
private func real(_ d: ArraySlice<UInt8>) -> Double { d.count == 4 ? Double(Float(bitPattern: UInt32(whole(d)))) : d.count == 8 ? Double(bitPattern: whole(d)) : 0 }

// MARK: - WebM

/// Opus in WebM, YouTube's best audio.
final class Webm: Unpacker {
    private let b: Bytes
    private(set) var form = SoundForm()
    private(set) var seconds = 0.0
    /// The file counts places from here.
    private var origin: Int64 = 0
    /// Where the music starts, and (time, place) all through it.
    private var first: Int64 = 0
    private var cues: [(time: Double, at: Int64)] = []
    /// One tick, in seconds.
    private var tick = 0.001
    private var cluster = 0.0
    private var track: UInt64 = 1

    init(_ b: Bytes) throws {
        self.b = b
        var length = 0.0, known = false, times: [(UInt64, UInt64)] = []
        reading: while true {
            let here = b.at, (id, size) = try Webm.element(b)
            switch id {
            case 0x18538067: origin = b.at // what's in it follows
            case 0x1549A966:
                for (i, d) in Webm.parts(try b.take(Int(size ?? 0))[...]) { if i == 0x2AD7B1 { tick = Double(whole(d)) / 1e9 } else if i == 0x4489 { length = real(d) } }
            case 0x1654AE6B:
                for (i, d) in Webm.parts(try b.take(Int(size ?? 0))[...]) where i == 0xAE && !known { known = read(track: d) }
            case 0x1C53BB6B:
                for (i, d) in Webm.parts(try b.take(Int(size ?? 0))[...]) where i == 0xBB {
                    let p = Webm.parts(d), place = p.first { $0.0 == 0xB7 }.map { Webm.parts($0.1) } ?? []
                    if let time = p.first(where: { $0.0 == 0xB3 }), let at = place.first(where: { $0.0 == 0xF1 }) { times.append((whole(time.1), whole(at.1))) }
                }
            case 0x1F43B675: first = here; b.go(here); break reading
            default: guard let size else { throw other("this file isn't put together right") }; b.skip(size)
            }
        }
        guard known else { throw other("there's no sound in this file that can be played") }
        seconds = max(length * tick - form.lead, 0)
        cues = times.map { (Double($0.0) * tick, origin + Int64($0.1)) }
    }

    private func read(track d: ArraySlice<UInt8>) -> Bool {
        var codec = "", number: UInt64 = 1, delay = 0.0
        var f = SoundForm()
        for (i, d) in Webm.parts(d) {
            switch i {
            case 0xD7: number = whole(d)
            case 0x86: codec = String(decoding: d, as: UTF8.self)
            case 0x63A2: f.cookie = Array(d)
            case 0x56AA: delay = Double(whole(d)) / 1e9
            case 0xE1: for (i, d) in Webm.parts(d) { if i == 0x9F { f.channels = Int(whole(d)) } }
            default: break
            }
        }
        guard codec.hasPrefix("A_OPUS") else { return false }
        f.name = "Opus"
        // The head says how much comes before the song, too.
        f.lead = delay > 0 ? delay : f.cookie.count > 11 ? Double(Int(f.cookie[10]) | Int(f.cookie[11]) << 8) / 48000 : 0
        form = f
        track = number
        return true
    }

    func next() throws -> Packet? {
        do {
            while true {
                let (id, size) = try Webm.element(b)
                switch id {
                case 0x1F43B675, 0x18538067: continue // what's in it follows
                case 0xE7: cluster = Double(try b.number(Int(size ?? 0))) * tick
                case 0xA3: if let p = try packet(b.take(Int(size ?? 0))[...], 0) { return p }
                case 0xA0:
                    let parts = Webm.parts(try b.take(Int(size ?? 0))[...])
                    // How much of the last one to leave out, in nanoseconds.
                    let extra = parts.first { $0.0 == 0x75A2 }.map { Double(whole($0.1)) / 1e9 } ?? 0
                    if let d = parts.first(where: { $0.0 == 0xA1 }), let p = try packet(d.1, extra < 1 ? Int(extra * 48000) : 0) { return p }
                default: guard let size else { return nil }; b.skip(size)
                }
            }
        } catch is TheEnd { return nil }
    }

    private func packet(_ d: ArraySlice<UInt8>, _ cut: Int) throws -> Packet? {
        var i = d.startIndex
        guard let n = Webm.vint(d, &i, keep: false), d.endIndex - i > 3, n == track else { return nil }
        let after = Int16(bitPattern: UInt16(d[i]) << 8 | UInt16(d[i + 1]))
        if d[i + 2] & 6 != 0 { throw other("this file isn't put together in a way Yield knows") }
        return Packet(data: Array(d[(i + 3)...]), time: cluster + Double(after) * tick, cut: cut)
    }

    func seek(_ to: Double) throws {
        if to <= 0 { return b.go(first) }
        if let c = cues.last(where: { $0.time <= to }) ?? cues.first { return b.go(c.at) }
        // The file doesn't say where what is: from one part to the next until it's there.
        var here = first
        b.go(first)
        do {
            while true {
                let at = b.at, (id, size) = try Webm.element(b)
                guard let size else { break }
                let end = b.at + size
                if id == 0x1F43B675 {
                    let (i, n) = try Webm.element(b)
                    if i == 0xE7, Double(try b.number(Int(n ?? 0))) * tick > to { break }
                    here = at
                }
                b.go(end)
            }
        } catch is TheEnd {}
        b.go(here)
    }

    // What everything in the file is made of: what it is, how long it is, and what's in it.

    static func element(_ b: Bytes) throws -> (id: UInt32, size: Int64?) {
        let a = try b.byte(), more = a.leadingZeroBitCount
        guard more < 4 else { throw other("this file isn't put together right") }
        var id = UInt32(a)
        for _ in 0..<more { id = id << 8 | UInt32(try b.byte()) }
        let s = try b.byte(), rest = s.leadingZeroBitCount
        guard rest < 8 else { throw other("this file isn't put together right") }
        var size = UInt64(s) & (0x7F >> UInt64(rest))
        for _ in 0..<rest { size = size << 8 | UInt64(try b.byte()) }
        return (id, size == (1 << UInt64(7 * (rest + 1))) - 1 ? nil : Int64(size))
    }
    static func vint(_ d: ArraySlice<UInt8>, _ i: inout Int, keep: Bool) -> UInt64? {
        guard i < d.endIndex else { return nil }
        let a = d[i], more = a.leadingZeroBitCount
        guard more < 8, i + more < d.endIndex else { return nil }
        var v = keep ? UInt64(a) : UInt64(a) & (0x7F >> UInt64(more))
        for k in 0..<more { v = v << 8 | UInt64(d[i + 1 + k]) }
        i += more + 1
        return v
    }
    static func parts(_ d: ArraySlice<UInt8>) -> [(UInt32, ArraySlice<UInt8>)] {
        var out: [(UInt32, ArraySlice<UInt8>)] = [], i = d.startIndex
        while let id = vint(d, &i, keep: true), let size = vint(d, &i, keep: false), size <= UInt64(d.endIndex - i), id <= UInt32.max { out.append((UInt32(id), d[i..<(i + Int(size))])); i += Int(size) }
        return out
    }
}

// MARK: - MP4

/// AAC in an MP4 that comes in pieces, YouTube's other audio.
final class Mp4: Unpacker {
    private let b: Bytes
    private(set) var form = SoundForm()
    private(set) var seconds = 0.0
    private var scale = 44100.0
    /// Where the music starts, and (time, place) of its pieces.
    private var first: Int64 = 0
    private var pieces: [(time: Double, at: Int64)] = []
    private var usual: (long: UInt32, size: UInt32) = (1024, 0)
    /// What's left of the piece that's being read.
    private var left: [(at: Int64, size: Int, time: Double)] = []
    private var clock: UInt64 = 0

    init(_ b: Bytes) throws {
        self.b = b
        reading: while true {
            let here = b.at, (type, size) = try Mp4.box(b)
            switch type {
            case "moov": try read(moov: b.take(Int(size))[...])
            case "sidx": read(sidx: try b.take(Int(size))[...], b.at)
            case "moof": first = here; b.go(here); break reading
            case "mdat": throw other("this one isn't in pieces")
            default: b.skip(size)
            }
        }
        guard !form.cookie.isEmpty else { throw other("there's no sound in this file that can be played") }
        if form.lead > 0, seconds > 0 { seconds = max(seconds - form.lead, 0) }
    }

    private static func box(_ b: Bytes) throws -> (String, Int64) {
        let n = try b.number(4), type = String(decoding: try b.take(4), as: UTF8.self)
        if n == 1 { return (type, Int64(try b.number(8)) - 16) }
        return (type, n == 0 ? b.length - b.at : Int64(n) - 8)
    }
    private static func boxes(_ d: ArraySlice<UInt8>) -> [(String, ArraySlice<UInt8>)] {
        var out: [(String, ArraySlice<UInt8>)] = [], i = d.startIndex
        while i + 8 <= d.endIndex {
            let n = Int(whole(d[i..<(i + 4)])), type = String(decoding: d[(i + 4)..<(i + 8)], as: UTF8.self), end = n == 0 ? d.endIndex : i + n
            guard end >= i + 8, end <= d.endIndex else { break }
            out.append((type, d[(i + 8)..<end]))
            i = end
        }
        return out
    }
    private static func inside(_ d: ArraySlice<UInt8>, _ path: String...) -> ArraySlice<UInt8>? { path.reduce(Optional(d)) { d, p in d.flatMap { boxes($0).first { $0.0 == p }?.1 } } }
    private static func num(_ d: ArraySlice<UInt8>, _ at: Int, _ n: Int) -> UInt64 { let i = d.startIndex + at; return i + n <= d.endIndex ? whole(d[i..<(i + n)]) : 0 }

    private func read(moov d: ArraySlice<UInt8>) throws {
        for (type, trak) in Mp4.boxes(d) where type == "trak" {
            guard let mdia = Mp4.inside(trak, "mdia"), let head = Mp4.inside(mdia, "mdhd"), let kind = Mp4.inside(mdia, "hdlr"), Mp4.num(kind, 8, 4) == 0x736F756E, // "soun"
                  let stsd = Mp4.inside(mdia, "minf", "stbl", "stsd") else { continue }
            let long = Mp4.num(head, 0, 1) == 1
            scale = max(Double(Mp4.num(head, long ? 20 : 12, 4)), 1)
            if seconds == 0 { seconds = Double(Mp4.num(head, long ? 24 : 16, long ? 8 : 4)) / scale }
            for (type, entry) in Mp4.boxes(stsd.dropFirst(8)) where type == "mp4a" {
                form.channels = Int(Mp4.num(entry, 16, 2))
                form.rate = Double(Mp4.num(entry, 24, 4)) / 65536
                if let esds = Mp4.inside(entry.dropFirst(28), "esds") { read(esds: esds.dropFirst(4)) }
            }
            // How much comes before the song.
            if let list = Mp4.inside(trak, "edts", "elst"), Mp4.num(list, 4, 4) > 0 {
                let long = Mp4.num(list, 0, 1) == 1, start = Mp4.num(list, long ? 16 : 12, long ? 8 : 4)
                if start < UInt64(scale) { form.lead = Double(start) / scale }
            }
        }
        if let trex = Mp4.inside(d, "mvex", "trex") { usual = (UInt32(Mp4.num(trex, 12, 4)), UInt32(Mp4.num(trex, 16, 4))) }
    }

    private func read(esds d: ArraySlice<UInt8>) {
        form.cookie = Array(d)
        form.name = "AAC"
        form.perPacket = 1024
        // Down to the part that says what kind of AAC it is.
        var i = d.startIndex
        func open(_ tag: UInt8) -> Bool {
            guard i < d.endIndex, d[i] == tag else { return false }
            i += 1
            while i < d.endIndex, d[i] & 0x80 != 0 { i += 1 }
            i += 1
            return i < d.endIndex
        }
        guard open(3) else { return }
        let flags = d[safe: i + 2] ?? 0
        i += 3 + (flags & 0x80 != 0 ? 2 : 0) + (flags & 0x20 != 0 ? 2 : 0)
        guard open(4) else { return }
        i += 13
        guard open(5), i + 1 < d.endIndex else { return }
        var bit = 0
        func bits(_ n: Int) -> Int { var v = 0; for _ in 0..<n { let at = i + bit / 8; v = v << 1 | (at < d.endIndex ? Int(d[at] >> UInt8(7 - bit % 8) & 1) : 0); bit += 1 }; return v }
        let rates = [96000.0, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350]
        func rate() -> Double { let n = bits(4); return n == 15 ? Double(bits(24)) : rates[safe: n] ?? 44100 }
        let kind = bits(5)
        form.rate = rate()
        let channels = bits(4)
        if channels > 0 { form.channels = channels == 7 ? 8 : channels }
        if kind == 5 || kind == 29 { form.wide = true; form.rate = rate(); form.perPacket = 2048; if kind == 29 { form.channels = 2 } }
    }

    /// Which piece starts when, and where.
    private func read(sidx d: ArraySlice<UInt8>, _ end: Int64) {
        let long = Mp4.num(d, 0, 1) == 1, scale = max(Double(Mp4.num(d, 8, 4)), 1)
        var time = Double(Mp4.num(d, 12, long ? 8 : 4)) / scale, at = end + Int64(Mp4.num(d, long ? 20 : 16, long ? 8 : 4))
        let from = long ? 28 : 20
        for i in 0..<Int(Mp4.num(d, from + 2, 2)) {
            let e = from + 4 + i * 12
            pieces.append((time, at))
            at += Int64(Mp4.num(d, e, 4) & 0x7FFFFFFF)
            time += Double(Mp4.num(d, e + 4, 4)) / scale
        }
        if !pieces.isEmpty { seconds = time }
    }

    private func read(moof d: ArraySlice<UInt8>, _ start: Int64) {
        guard let traf = Mp4.inside(d, "traf"), let head = Mp4.inside(traf, "tfhd") else { return }
        let flags = Mp4.num(head, 0, 4) & 0xFFFFFF
        var i = 8, base = start, (long, size) = usual
        if flags & 1 != 0 { base = Int64(Mp4.num(head, i, 8)); i += 8 }
        if flags & 2 != 0 { i += 4 }
        if flags & 8 != 0 { long = UInt32(Mp4.num(head, i, 4)); i += 4 }
        if flags & 16 != 0 { size = UInt32(Mp4.num(head, i, 4)) }
        if let t = Mp4.inside(traf, "tfdt") { clock = Mp4.num(t, 4, Mp4.num(t, 0, 1) == 1 ? 8 : 4) }
        var at = base
        for (type, run) in Mp4.boxes(traf) where type == "trun" {
            let flags = Mp4.num(run, 0, 4) & 0xFFFFFF
            var i = 8
            if flags & 1 != 0 { at = base + Int64(Int32(bitPattern: UInt32(Mp4.num(run, i, 4)))); i += 4 }
            if flags & 4 != 0 { i += 4 }
            for _ in 0..<Int(Mp4.num(run, 4, 4)) {
                var (l, s) = (long, size)
                if flags & 0x100 != 0 { l = UInt32(Mp4.num(run, i, 4)); i += 4 }
                if flags & 0x200 != 0 { s = UInt32(Mp4.num(run, i, 4)); i += 4 }
                if flags & 0x400 != 0 { i += 4 }
                if flags & 0x800 != 0 { i += 4 }
                left.append((at, Int(s), Double(clock) / scale))
                at += Int64(s)
                clock += UInt64(l)
            }
        }
        left.reverse()
    }

    func next() throws -> Packet? {
        do {
            while left.isEmpty {
                let here = b.at, (type, size) = try Mp4.box(b)
                if type == "moof" { read(moof: try b.take(Int(size))[...], here); if let last = left.first { after = last.at + Int64(last.size) } } else { b.skip(size) }
            }
            let s = left.removeLast()
            b.go(s.at)
            let d = try b.take(s.size)
            if left.isEmpty { b.go(after) }
            return Packet(data: d, time: s.time)
        } catch is TheEnd { return nil }
    }
    /// Where the piece that's being read ends.
    private var after: Int64 = 0

    func seek(_ to: Double) throws {
        left = []
        guard to > 0, !pieces.isEmpty else { return b.go(first) }
        b.go((pieces.last { $0.time <= to } ?? pieces[0]).at)
        // Within the piece, up to the packet before that time.
        guard let p = try next() else { return }
        _ = p
        let i = left.lastIndex { $0.time > to - 0.05 } ?? 0
        left = Array(left[...i])
    }
}

// MARK: - which of them

enum Unpack {
    /// Takes a song's file apart; nil for the kinds the phone itself knows better.
    static func open(_ s: Source, stop: @escaping () -> Bool = { false }) throws -> Unpacker? {
        switch s {
        case .coming(let c): return c.ext == "webm" ? try Webm(Bytes(s, stop: stop)) : try Mp4(Bytes(s, stop: stop))
        case .whole(let u):
            switch u.pathExtension.lowercased() {
            case "webm", "weba", "mka": return try Webm(Bytes(s, stop: stop))
            // (Most are made in one piece, and the phone reads those itself.)
            case "m4a", "mp4": return try? Mp4(Bytes(s, stop: stop))
            default: return nil
            }
        }
    }
    /// How many samples an Opus packet has: its first byte says so.
    static func opusFrames(_ d: [UInt8]) -> Int {
        guard let a = d.first else { return 960 }
        let c = Int(a >> 3), one = c >= 16 ? 120 << (c & 3) : c >= 12 ? 480 << (c & 1) : [480, 960, 1920, 2880][c & 3]
        return one * (a & 3 == 0 ? 1 : a & 3 == 3 ? Int((d[safe: 1] ?? 1) & 63) : 2)
    }
}
