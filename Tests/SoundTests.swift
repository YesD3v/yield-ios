// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

@testable import Core
import Foundation
import Testing

private func big(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(truncatingIfNeeded: v >> (8 * (n - 1 - $0))) } }

/// Files like YouTube's, put together by hand.
private enum Made {
    static func file(_ d: [UInt8], _ ext: String) throws -> URL { let u = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(ext)"); try Data(d).write(to: u); return u }

    // MARK: WebM
    private static func e(_ id: UInt32, _ body: [UInt8]) -> [UInt8] { Array(big(Int(id), 4).drop { $0 == 0 }) + [0x01] + big(body.count, 7) + body }
    /// Three seconds of 20 ms packets, a cluster a second; packet n starts with the byte n.
    static func webm(cues: Bool, cut: Bool = true) -> [UInt8] {
        let head = e(0x1549A966, e(0x2AD7B1, big(1_000_000, 3)) + e(0x4489, withUnsafeBytes(of: Double(3000).bitPattern.bigEndian, Array.init)))
        let opus: [UInt8] = Array("OpusHead".utf8) + [1, 2, 0x38, 0x01, 0x80, 0xBB, 0, 0, 0, 0, 0]
        let tracks = e(0x1654AE6B, e(0xAE, e(0xD7, [1]) + e(0x83, [2]) + e(0x86, Array("A_OPUS".utf8)) + e(0x63A2, opus) + e(0x56AA, big(6_500_000, 4)) + e(0xE1, e(0x9F, [2]))))
        let clusters = (0..<3).map { c -> [UInt8] in
            e(0x1F43B675, e(0xE7, big(c * 1000, 2)) + (0..<50).flatMap { i -> [UInt8] in
                let n = c * 50 + i, block: [UInt8] = [0x81] + big(i * 20, 2) + [0x80, UInt8(n), 0xFC, 7]
                return cut && n == 149 ? e(0xA0, e(0xA1, block) + e(0x75A2, big(10_000_000, 4))) : e(0xA3, block)
            })
        }
        func index(_ from: Int) -> [UInt8] { var at = from; return e(0x1C53BB6B, clusters.enumerated().flatMap { c, d -> [UInt8] in defer { at += d.count }; return e(0xBB, e(0xB3, big(c * 1000, 2)) + e(0xB7, e(0xF7, [1]) + e(0xF1, big(at, 4)))) }) }
        let front = head + tracks, places = cues ? index(front.count + index(0).count) : []
        return e(0x1A45DFA3, e(0x4282, Array("webm".utf8))) + e(0x18538067, front + places + clusters.flatMap { $0 })
    }

    // MARK: MP4
    private static func b(_ type: String, _ body: [UInt8]) -> [UInt8] { big(body.count + 8, 4) + Array(type.utf8) + body }
    /// Two pieces of 40 packets each.
    static func mp4() -> [UInt8] {
        let esds: [UInt8] = [0, 0, 0, 0, 3, 0x80, 0x80, 0x80, 0x22, 0, 0, 0, 4, 0x80, 0x80, 0x80, 0x14, 0x40, 0x15] + [UInt8](repeating: 0, count: 11) + [5, 0x80, 0x80, 0x80, 2, 0x12, 0x10, 6, 0x80, 0x80, 0x80, 1, 2]
        let entry = b("mp4a", [UInt8](repeating: 0, count: 16) + big(2, 2) + big(16, 2) + big(0, 4) + big(44100 << 16, 4) + b("esds", esds))
        let trak = b("trak", b("edts", b("elst", big(0, 4) + big(1, 4) + big(0, 4) + big(1024, 4) + big(0x10000, 4))) + b("mdia", b("mdhd", big(0, 12) + big(44100, 4) + big(0, 8)) + b("hdlr", big(0, 8) + Array("soun".utf8) + big(0, 12)) + b("minf", b("stbl", b("stsd", big(0, 4) + big(1, 4) + entry)))))
        let moov = b("moov", trak + b("mvex", b("trex", big(0, 4) + big(1, 4) + big(1, 4) + big(1024, 4) + big(0, 4) + big(0, 4))))
        let parts = (0..<2).map { p -> [UInt8] in
            func moof(_ at: Int) -> [UInt8] { b("moof", b("mfhd", big(0, 8)) + b("traf", b("tfhd", big(0x020000, 4) + big(1, 4)) + b("tfdt", big(0, 4) + big(p * 40 * 1024, 4)) + b("trun", big(0x000201, 4) + big(40, 4) + big(at, 4) + (0..<40).flatMap { big(3 + $0 % 2, 4) }))) }
            return moof(moof(0).count + 8) + b("mdat", (0..<40).flatMap { i -> [UInt8] in [UInt8](repeating: UInt8(p * 40 + i), count: 3 + i % 2) })
        }
        let sidx = b("sidx", big(0, 4) + big(1, 4) + big(44100, 4) + big(0, 4) + big(0, 4) + big(2, 4) + parts.flatMap { big($0.count, 4) + big(40 * 1024, 4) + big(0, 4) })
        return b("ftyp", Array("dash".utf8) + big(0, 4)) + moov + sidx + parts.flatMap { $0 }
    }
}

/// (One after the other: they use the same folder.)
@Suite(.serialized) struct Files {
    @Test func aSongIsReadAfterItWasTidiedAway() throws {
        try FileManager.default.createDirectory(at: Yt.incoming, withIntermediateDirectories: true)
        let all = (0..<300_000).map { UInt8(truncatingIfNeeded: $0 / 7) }, song = SongFile("test", Int64(all.count), "webm", 20)
        song.append(Data(all[..<100_000])); song.append(Data(all[100_000...]))
        #expect(song.complete)
        song.drop()
        #expect(!FileManager.default.fileExists(atPath: song.file.path))
        let b = try Bytes(.coming(song)), to = FileManager.default.temporaryDirectory.appendingPathComponent("tidied-\(UInt32.random(in: 0 ... .max))")
        #expect(try b.take(all.count) == all)
        try song.copy(to: to)
        #expect(try Data(contentsOf: to) == Data(all))
        try FileManager.default.removeItem(at: to)
    }

    private func all(_ u: Unpacker) throws -> [Packet] { var out: [Packet] = []; while let p = try u.next() { out.append(p) }; return out }

    @Test(arguments: [true, false]) func webm(cues: Bool) throws {
        let u = try Webm(Bytes(.whole(Made.file(Made.webm(cues: cues), "webm"))))
        #expect(u.form.name == "Opus" && u.form.channels == 2 && abs(u.form.lead - 0.0065) < 1e-9 && abs(u.seconds - 2.9935) < 1e-6 && u.form.cookie.count == 19)
        let p = try all(u)
        #expect(p.count == 150 && p.map { Int($0.data[0]) } == Array(0..<150) && abs(p[75].time - 1.5) < 1e-9 && p[149].cut == 480 && p[148].cut == 0)
        #expect(try u.next() == nil)
        try u.seek(2.5)
        #expect(try u.next()?.data[0] == 100, "it's the start of the third cluster")
        try u.seek(0.3)
        #expect(try u.next()?.data[0] == 0)
        try u.seek(0)
        #expect(try all(u).count == 150)
    }
    @Test func mp4() throws {
        let u = try Mp4(Bytes(.whole(Made.file(Made.mp4(), "m4a"))))
        #expect(u.form.name == "AAC" && u.form.rate == 44100 && u.form.channels == 2 && u.form.perPacket == 1024 && !u.form.wide && u.form.cookie.first == 3)
        #expect(abs(u.form.lead - 1024.0 / 44100) < 1e-9 && abs(u.seconds - 79 * 1024.0 / 44100) < 1e-6)
        let p = try all(u)
        #expect(p.count == 80 && p.enumerated().allSatisfy { i, p in p.data == [UInt8](repeating: UInt8(i), count: 3 + i % 40 % 2) && abs(p.time - Double(i) * 1024 / 44100) < 1e-6 })
        try u.seek(1.2)
        let q = try #require(try u.next())
        #expect(q.time <= 1.2 && q.time > 1.05 && q.data[0] == UInt8((q.time * 44100 / 1024).rounded()))
        #expect(try all(u).last?.data[0] == 79)
        try u.seek(0)
        #expect(try all(u).count == 80)
    }
    @Test func aSongThatIsStillComing() async throws {
        Store.open(data: FileManager.default.temporaryDirectory.appendingPathComponent("d"), local: FileManager.default.temporaryDirectory.appendingPathComponent("l"))
        Yt.open(Store.local)
        let d = Made.webm(cues: true), s = SongFile("test", Int64(d.count), "webm", 3)
        Thread.detachNewThread { for p in d.chunks(700) { s.append(Data(p)); Thread.sleep(forTimeInterval: 0.002) } }
        let got = try await Task.detached { () -> Int in let u = try Webm(Bytes(.coming(s))); var n = 0; while try u.next() != nil { n += 1 }; return n }.value
        #expect(got == 150 && s.complete)
        // One that breaks off says so, but only where nothing comes any more.
        let b = SongFile("broken", Int64(d.count), "webm", 3)
        b.append(Data(d.prefix(d.count / 2)))
        b.fail(.refused)
        #expect(throws: Trouble.self) { let u = try Webm(Bytes(.coming(b))); while try u.next() != nil {} }
        #expect(b.available == Int64(d.count / 2))
    }
    @Test func whichSizePacketsHave() { #expect([0xFC, 0xF8, 0x08, 0x78, 0x7B].map { Unpack.opusFrames([UInt8($0), 3]) } == [960, 960, 960, 960, 2880]) }
}

struct Sound_ {
    private let rate = 48000.0
    private func sine(_ hz: Double, _ seconds: Double, _ loud: Float = 0.5) -> [Float] { (0..<Int(seconds * rate)).flatMap { i -> [Float] in let v = loud * Float(sin(2 * .pi * hz * Double(i) / rate)); return [v, v] } }
    private func crossings(_ s: [Float]) -> Int { var n = 0; for i in stride(from: 2, to: s.count, by: 2) where s[i - 2] <= 0 && s[i] > 0 { n += 1 }; return n }

    /// (Fed in pieces, as while a song plays.)
    private func stretched(_ s: [Float], _ speed: Double, _ pitch: Double) -> [Float] {
        let line = FrameLine(), st = Stretch(Int(rate)), block = Samples(2048)
        var out: [Float] = [], at = 0
        while true {
            if line.frames < 9600, at < s.count { let n = min(4096, s.count - at), d = line.grow(n); for i in 0..<n { d[i] = s[at + i] }; line.grown(n); at += n; continue }
            let n = st.read(block.p, 2048, speed, pitch, line)
            if n == 0 { return out }
            for i in 0..<n { out.append(block[i]) }
        }
    }
    @Test func speedAndPitch() {
        let s = sine(440, 3)
        for (speed, pitch) in [(1.5, 1.0), (0.7, 1.0), (1.0, 1.25), (1.25, 1.25), (0.85, 0.85), (2.0, 0.5)] {
            let o = stretched(s, speed, pitch), long = Double(o.count / 2) / rate
            #expect(abs(long - 3 / speed) < 0.15, "\(speed) \(pitch): \(long) s")
            let hz = Double(crossings(o)) / long
            #expect(abs(hz - 440 * pitch) < 440 * pitch * 0.03, "\(speed) \(pitch): \(hz) Hz")
        }
        #expect(stretched(s, 1, 1) == s, "as it is, not a sample is touched")
    }
    @Test func effects() {
        func through(_ s: [Float], _ fx: Fx, lufs: Double? = nil) -> [Float] {
            let c = Chain(rate), m = Samples(s.count)
            for i in s.indices { m[i] = s[i] }
            for at in stride(from: 0, to: s.count, by: 2048) { c.run(m.p + at, min(2048, s.count - at), fx, lufs) }
            return (0..<s.count).map { m[$0] }
        }
        func strong(_ s: [Float]) -> Double { (s.suffix(s.count / 2).reduce(0.0) { $0 + Double($1 * $1) } / Double(s.count / 2)).squareRoot() }
        let s = sine(230, 2), late = Int(rate * 0.003) - 1
        let plain = through(s, Fx())
        #expect(zip(plain.dropFirst(late * 2), s).allSatisfy { abs($0 - $1) < 1e-6 }, "switched off, it's only a moment later")
        // The equalizer does what its curve says. (Half of the most it lifts is taken off again, to leave room.)
        var fx = Fx(eqOn: true)
        fx.eq = [0, 6, 0, 0, 0]
        let db = 20 * log10(strong(through(sine(230, 2, 0.1), fx)) / strong(sine(230, 2, 0.1)))
        #expect(abs(db - (eqResponse(fx.eq, 230) - 3)) < 0.2 && abs(eqResponse(fx.eq, 230) - 6) < 0.3, "\(db)")
        // Nothing gets over full scale, however loud.
        let loud = through(sine(230, 1, 3), Fx(level: true), lufs: -14)
        #expect(loud.map(abs).max()! <= 0.9851)
        // The same loudness: a song at -8 is turned down by 6 dB for -14.
        #expect(abs(20 * log10(strong(through(s, Fx(level: true), lufs: -8)) / strong(s)) + 6) < 0.1)
        for f in [Fx(reverb: 0.8, room: 2), Fx(orbit: true, orbitSeconds: 3), Fx(reverb: 0.3, room: 0, orbit: true, eqOn: true, eq: [6, -6, 6, -6, 6], level: true)] { let o = through(s, f, lufs: -11); #expect(o.allSatisfy { $0.isFinite && abs($0) <= 0.99 } && strong(o) > 0.05) }
    }
    @Test func spectrum() {
        let sp = Spectrum(), m = Samples(2048), s = sine(1000, 0.1)
        for i in 0..<2048 { m[i] = s[i * 2] }
        let l = sp.of(m.p, rate), top = l.firstIndex(of: l.max()!)!
        #expect((16...18).contains(top), "1000 Hz is in band \(top)")
    }

    @Test func theLine() {
        let r = Ring(), l = Samples(4096), q = Samples(4096)
        func put(_ n: Int, _ v: Float) { let s = Samples(n * 2, v); r.write(s.p, n) }
        r.play(256, l.p, q.p, 1, 1)
        #expect(l[0] == 0 && r.read == 0)
        put(2000, 0.5)
        r.play(256, l.p, q.p, 1, 1)
        #expect(l[255] == 0 && r.read == 0, "closed, nothing is taken out")
        r.isOpen = true
        r.play(1000, l.p, q.p, 1, 1)
        #expect(l[0] < 0.01 && l[999] == 0.5 && q[999] == 0.5 && r.read == 1000 && r.isMoving && !r.isEmpty, "it comes in softly")
        // Something else is wanted: what was there goes out softly, and the new starts right behind it.
        r.watch(r.end + 500)
        r.clear()
        #expect(r.ahead == 0)
        put(1000, -0.25)
        r.play(1024, l.p, q.p, 1, 1)
        #expect(l[0] > 0.45 && l[239] < 0.01 && l[1023] == -0.25, "\(l[0]) \(l[239]) \(l[1023])")
        let far = r.read
        r.isOpen = false
        r.play(1024, l.p, q.p, 1, 1)
        #expect(l[1023] == 0 && r.read - far <= 241)
        r.isOpen = true
        r.play(4096, l.p, q.p, 1, 1)
        #expect(r.isEmpty && l[4095] == 0 && r.read == r.end)
    }
    @Test func whatIsHeardWhen() {
        let r = Ring(), l = Samples(480), q = Samples(480), s = Samples(960 * 2)
        for i in 0..<960 { s[i * 2] = Float(i); s[i * 2 + 1] = Float(i) }
        r.write(s.p, 960)
        r.isOpen = true
        // A clock that ticks a thousand times a second; these ten milliseconds go out at 5000.
        r.play(480, l.p, q.p, 5000, 10)
        #expect(r.heard(5010, 0, 1000) == 480 && r.heard(5000, 0, 1000) == 0 && r.heard(5005, 0, 1000) == 240)
        #expect(r.heard(5010, 0.005, 1000) == 240, "through headphones that are 5 ms late")
        let o = Samples(4)
        r.look(o.p, 4, 480)
        #expect((0..<4).map { o[$0] } == [476, 477, 478, 479])
    }
}
