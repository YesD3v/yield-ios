// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import AudioToolbox
import Foundation

/// A song as sound: 48 000 stereo samples a second, from wherever it's asked to start.
protocol Sounding: AnyObject {
    var seconds: Double { get }
    /// What it's made of, for Settings.
    var about: String { get }
    /// Puts some more of it in the line. False when there's no more.
    func read(into line: FrameLine) throws -> Bool
    func seek(_ to: Double) throws
}

enum Sounds {
    static func open(_ s: Source, stop: @escaping () -> Bool) throws -> Sounding {
        if let u = try Unpack.open(s, stop: stop) { return try Decoded(u, s) }
        guard case .whole(let u) = s else { throw other("this file can't be played") }
        return try OwnFile(u)
    }
    fileprivate static func floats(_ channels: Int) -> AudioStreamBasicDescription {
        let n = UInt32(channels * 4)
        return AudioStreamBasicDescription(mSampleRate: Ring.RATE, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: n, mFramesPerPacket: 1, mBytesPerFrame: n,
            mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 32, mReserved: 0)
    }
    /// Any number of channels as two.
    fileprivate static func put(_ s: UnsafePointer<Float>, _ frames: Int, _ mix: [(l: Float, r: Float)], into line: FrameLine) {
        if frames <= 0 { return }
        let d = line.grow(frames * 2)
        if mix.count == 2 { d.update(from: s, count: frames * 2) } else { Surround.put(s, frames, mix, d) }
        line.grown(frames * 2)
    }
    fileprivate static func words(_ name: String, _ rate: Double, _ channels: Int, _ bytes: Int64, _ seconds: Double) -> String {
        "\(name) · \(rate / 1000) kHz · \(channels) ch" + (seconds > 1 && bytes > 0 ? " · \(Int(Double(bytes) * 8 / seconds / 1000)) kbps" : "")
    }
}

/// YouTube's audio: Yield takes the file apart, and the phone's own decoder makes sound of it.
private final class Decoded: Sounding {
    private static let ROOM = 2048
    private let from: Unpacker, channels: Int, perPacket: Double, mix: [(l: Float, r: Float)]
    private var converter: AudioConverterRef?
    private let out: Samples
    private var packet = UnsafeMutableRawPointer.allocate(byteCount: 8192, alignment: 16), room = 8192
    private let says = UnsafeMutablePointer<AudioStreamPacketDescription>.allocate(capacity: 1)
    /// The first one after a jump, looked at already.
    private var waiting: Packet?
    private var trouble: Error?
    private var over = false, bad = 0
    /// Samples to leave out before it starts; how many came out since the last jump, and how many of those are the song's.
    private var skip = 0, made = 0, fed = 0.0, last = Int.max
    let about: String
    var seconds: Double { from.seconds }

    init(_ u: Unpacker, _ s: Source) throws {
        from = u
        let f = u.form
        channels = f.channels.clamped(1, 8)
        mix = Surround.weights(channels, f.name == "Opus" ? .between : .middle)
        waiting = try u.next()
        let frames = f.name == "Opus" ? Unpack.opusFrames(waiting?.data ?? []) : f.perPacket
        perPacket = Double(frames) / f.rate
        out = Samples(Decoded.ROOM * channels)
        let bytes: Int64
        switch s { case .whole(let u): bytes = Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0); case .coming(let c): bytes = c.length }
        about = Sounds.words(f.name, f.rate, channels, bytes, u.seconds)
        var a = AudioStreamBasicDescription(mSampleRate: f.rate, mFormatID: f.name == "Opus" ? kAudioFormatOpus : f.wide ? kAudioFormatMPEG4AAC_HE : kAudioFormatMPEG4AAC, mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: UInt32(frames),
            mBytesPerFrame: 0, mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 0, mReserved: 0)
        var b = Sounds.floats(channels)
        let r = AudioConverterNew(&a, &b, &converter)
        guard r == noErr, let converter else { throw other("this phone can't play \(f.name) (\(r))") }
        // (Opus does without; AAC doesn't.)
        if !f.cookie.isEmpty { _ = f.cookie.withUnsafeBytes { AudioConverterSetProperty(converter, kAudioConverterDecompressionMagicCookie, UInt32($0.count), $0.baseAddress!) } }
        if f.rate != Ring.RATE { var q = UInt32(kAudioConverterQuality_Max); AudioConverterSetProperty(converter, kAudioConverterSampleRateConverterQuality, 4, &q) }
        skip = Int((f.lead * Ring.RATE).rounded())
    }
    deinit { if let converter { AudioConverterDispose(converter) }; packet.deallocate(); says.deallocate() }

    func seek(_ to: Double) throws {
        if let converter { AudioConverterReset(converter) }
        over = false; trouble = nil; bad = 0; made = 0; fed = 0; last = .max
        // From a little earlier: the decoder has to get going first.
        let place = to + from.form.lead, early = max(place - 0.09, 0)
        try from.seek(early)
        waiting = try from.next()
        while let w = waiting, w.time + perPacket <= early { waiting = try from.next() }
        skip = max(Int(((place - (waiting?.time ?? place)) * Ring.RATE).rounded()), 0)
    }

    /// The decoder wants another packet.
    private static let feed: AudioConverterComplexInputDataProc = { _, count, list, says, user in
        let me = Unmanaged<Decoded>.fromOpaque(user!).takeUnretainedValue()
        count.pointee = 0
        do {
            let first = me.waiting
            me.waiting = nil
            guard !me.over, let p = try first ?? me.from.next() else { me.over = true; return noErr }
            if p.data.count > me.room { me.packet.deallocate(); me.room = p.data.count * 2; me.packet = .allocate(byteCount: me.room, alignment: 16) }
            p.data.withUnsafeBytes { if let b = $0.baseAddress { me.packet.copyMemory(from: b, byteCount: $0.count) } }
            me.fed += me.perPacket * Ring.RATE
            if p.cut > 0 { me.last = Int(me.fed.rounded()) - p.cut }
            list.pointee.mNumberBuffers = 1
            list.pointee.mBuffers = AudioBuffer(mNumberChannels: UInt32(me.channels), mDataByteSize: UInt32(p.data.count), mData: me.packet)
            me.says.pointee = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(p.data.count))
            says?.pointee = me.says
            count.pointee = 1
            return noErr
        } catch { me.trouble = error; return 0x73746F70 } // "stop"
    }

    func read(into line: FrameLine) throws -> Bool {
        guard let converter else { return false }
        var n = UInt32(Decoded.ROOM)
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: UInt32(channels), mDataByteSize: UInt32(Decoded.ROOM * channels * 4), mData: out.p))
        let r = AudioConverterFillComplexBuffer(converter, Decoded.feed, Unmanaged.passUnretained(self).toOpaque(), &n, &list, nil)
        let frames = Int(n), left = min(skip, frames), here = min(frames, max(last - made, 0))
        skip -= left
        made += frames
        Sounds.put(out.p + left * channels, here - left, mix, into: line)
        if let t = trouble { trouble = nil; throw t }
        if r != noErr {
            // A broken packet costs a moment of silence, not the song.
            bad += 1
            if bad > 20 { throw other("the sound can't be read (\(r))") }
            AudioConverterReset(converter)
            return true
        }
        return !(over && frames == 0)
    }
}

/// A file of your own, in any kind the phone knows.
private final class OwnFile: Sounding {
    private static let ROOM = 4096
    private var file: ExtAudioFileRef?
    private let channels: Int, rate: Double, out: Samples, mix: [(l: Float, r: Float)]
    let seconds: Double, about: String

    init(_ u: URL) throws {
        var f: ExtAudioFileRef?
        let r = ExtAudioFileOpenURL(u as CFURL, &f)
        guard r == noErr, let f else { throw other("this file can't be played (\(r))") }
        var a = AudioStreamBasicDescription(), n = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        ExtAudioFileGetProperty(f, kExtAudioFileProperty_FileDataFormat, &n, &a)
        var frames: Int64 = 0
        n = 8
        ExtAudioFileGetProperty(f, kExtAudioFileProperty_FileLengthFrames, &n, &frames)
        channels = Int(a.mChannelsPerFrame).clamped(1, 8)
        rate = a.mSampleRate > 0 ? a.mSampleRate : 44100
        mix = Surround.weights(channels, [kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2, kAudioFormatAppleLossless].contains(a.mFormatID) ? .middle : .left)
        seconds = Double(frames) / rate
        out = Samples(OwnFile.ROOM * channels)
        let kind = withUnsafeBytes(of: a.mFormatID.bigEndian) { String(decoding: $0, as: UTF8.self) }.trimmed.without(prefix: ".").uppercased()
        about = Sounds.words(kind == "LPCM" ? "PCM" : kind == "ALAC" ? "ALAC" : kind == "MP3" ? "MP3" : kind, rate, channels, Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0), seconds)
        var b = Sounds.floats(channels)
        let s = ExtAudioFileSetProperty(f, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &b)
        guard s == noErr else { ExtAudioFileDispose(f); throw other("this file can't be played (\(s))") }
        file = f
    }
    deinit { if let file { ExtAudioFileDispose(file) } }

    func read(into line: FrameLine) throws -> Bool {
        guard let file else { return false }
        var n = UInt32(OwnFile.ROOM)
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: UInt32(channels), mDataByteSize: UInt32(OwnFile.ROOM * channels * 4), mData: out.p))
        let r = ExtAudioFileRead(file, &n, &list)
        if r != noErr { throw other("the file can't be read (\(r))") }
        Sounds.put(out.p, Int(n), mix, into: line)
        return n > 0
    }
    func seek(_ to: Double) throws { if let file { ExtAudioFileSeek(file, Int64(max(to, 0) * rate)) } }
}
