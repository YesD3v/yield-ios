// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import AVFoundation
import Foundation

/// Plays songs. A thread of its own turns them into sound, a little ahead of what's heard, and it knows the song after this one, so that one
/// starts without a gap. What plays next is up to the queue.
final class Engine: @unchecked Sendable {
    static let shared = Engine()
    private static let BLOCK = 1024

    /// A song that plays, or will.
    final class Item: @unchecked Sendable {
        let song: Track
        fileprivate(set) var from: Double
        fileprivate(set) var source: Source?
        fileprivate var trouble: Error?
        fileprivate var sound: Sounding?
        fileprivate var lufs: Double?
        fileprivate let asked = Date()
        fileprivate init(_ t: Track, _ from: Double) { song = t; self.from = from; lufs = Yt.loudness(of: t) }
    }
    /// What's wanted. `taken`: the next one, being made already while the end of this one still plays. `fresh` goes up when what was made is thrown away.
    private struct Plan { var now: Item?, next: Item?, taken: Item?, fresh = 0 }
    /// From this sample on it's this song, at this second of it, this fast.
    private struct Mark { let at: Int, item: Item, time: Double, speed: Double }

    // What the queue hears about, on the main thread.
    /// The next song took over by itself.
    var onNext: @MainActor (Track) -> Void = { _ in }
    var onEnded: @MainActor () -> Void = {}
    var onTrouble: @MainActor (Error) -> Void = { _ in }
    var onState: @MainActor () -> Void = {}
    var onLength: @MainActor (Double) -> Void = { _ in }

    let ring = Ring()
    private let plan = Guarded(Plan()), marks = Guarded<[Mark]>([]), effects = Guarded(Fx())
    private lazy var speaker = Speaker(ring) { [unowned self] in pause() }
    private let ticks: Double = { var t = mach_timebase_info_data_t(); mach_timebase_info(&t); return 1e9 * Double(t.denom) / Double(t.numer) }()

    /// It should play (and does, once there's something to play).
    private(set) var wants = false
    private(set) var playing = false
    /// It's being fetched.
    private(set) var busy = false
    private(set) var startedIn = 0
    private var asked: Date?
    /// The screen is off: more is made at once, so the phone wakes up less often.
    var far = false { didSet { ring.bell.signal() } }

    private init() {
        let t = Thread { [unowned self] in work() }
        t.name = "sound"
        t.qualityOfService = .userInteractive
        t.stackSize = 1 << 20
        t.start()
    }

    // MARK: - what the queue asks for

    private func item(_ t: Track, _ from: Double = 0) -> Item {
        let i = Item(t, from)
        Task.detached(priority: .userInitiated) { [self] in
            do { let s = try await Yt.audio(t); plan.with { _ in i.source = s; if i.lufs == nil { i.lufs = Yt.loudness(of: t) } } } catch { plan.with { _ in i.trouble = error } }
            ring.bell.signal()
        }
        return i
    }

    /// Plays this song now. If it's the one that's ready to come next, it starts at once.
    @MainActor func play(_ t: Track, from: Double, paused: Bool) {
        let ready = plan.with { p -> Item? in from == 0 && p.next?.song.key == t.key && p.next?.trouble == nil ? p.next : nil }
        let i = ready ?? item(t, from)
        plan.with { p in i.from = from; p.now = i; p.next = nil; p.taken = nil; p.fresh += 1 }
        asked = paused ? nil : Date()
        want(!paused)
    }
    /// What comes after this song.
    @MainActor func next(_ t: Track?) {
        let (has, taken) = plan.with { ($0.next?.song.key, $0.taken?.song.key) }
        if let taken {
            if taken == t?.key { return }
            // The wrong one is being made already: back to this one, and then on with the right one.
            let at = position
            let i = t.map { item($0) }
            plan.with { p in p.now?.from = at; p.next = i; p.taken = nil; p.fresh += 1 }
        } else {
            if has == t?.key { return }
            let i = t.map { item($0) }
            plan.with { $0.next = i }
        }
        ring.bell.signal()
    }
    @MainActor func seek(_ to: Double) {
        plan.with { p in
            p.now?.from = max(to, 0)
            if p.next == nil { p.next = p.taken }
            p.taken = nil
            p.fresh += 1
        }
        ring.bell.signal()
    }
    @MainActor func stop() { plan.with { p in p.now = nil; p.next = nil; p.taken = nil; p.fresh += 1 }; want(false) }
    @MainActor func resume() { want(true) }
    @MainActor func pause() { want(false) }
    @MainActor private func want(_ on: Bool) {
        wants = on
        if on { speaker.start() } else { speaker.rest() }
        ring.isOpen = on
        ring.bell.signal()
        state()
        onState()
    }
    @MainActor var pauseOnUnplug: Bool { get { speaker.pauseOnUnplug } set { speaker.pauseOnUnplug = newValue } }

    /// There's a song in it.
    var isLoaded: Bool { plan.with { $0.now != nil } }
    var fx: Fx { get { effects.value } set { effects.value = newValue } }
    /// How loud the playing song is, once that's known.
    func know(_ lufs: Double?, of t: Track) { plan.with { p in for i in [p.now, p.next, p.taken] where i?.song.key == t.key { i?.lufs = lufs } } }

    // MARK: - where it is

    /// Where the song is in seconds, as it's heard right now: also through headphones that are a moment late.
    var position: Double {
        guard let now = plan.with({ $0.now }) else { return 0 }
        let h = ring.heard(mach_absolute_time(), speaker.late, ticks)
        return marks.with { all in
            guard let i = all.lastIndex(where: { $0.item === now && $0.at <= h }) else { return all.first { $0.item === now }?.time ?? now.from }
            let m = all[i], end = all[safe: i + 1]?.at ?? ring.end
            return max(m.time + Double(min(h, end) - m.at) / Ring.RATE * m.speed, 0)
        }
    }
    /// How much of it is here, in seconds.
    var buffered: Double {
        let (source, long) = plan.with { ($0.now?.source, $0.now?.sound?.seconds ?? 0) }
        switch source { case .whole?: return long; case .coming(let f)?: return f.length > 0 ? Double(f.available) / Double(f.length) * max(long, f.seconds) : 0; case nil: return 0 }
    }
    /// The samples that are heard right now, the oldest first. False when nothing is.
    func look(_ out: UnsafeMutablePointer<Float>, _ n: Int) -> Bool {
        guard ring.isMoving else { return false }
        ring.look(out, n, ring.heard(mach_absolute_time(), speaker.late, ticks))
        return true
    }

    /// What the playing song is made of, and what's done to it.
    var about: String {
        guard let i = plan.with({ $0.now }) else { return "–" }
        let f = fx
        var out = [String]()
        if let s = i.sound { out.append(s.about) }
        if startedIn > 0 { out.append("started in \(startedIn) ms") }
        out.append("buffered \(Int(max(buffered - position, 0))) s")
        if let l = i.lufs { out.append(String(format: "%.1f LUFS", l)) }
        if f.speed != 1 || f.pitch != 1 { out.append(String(format: "×%.2f, pitch ×%.2f", f.speed, f.pitch)) }
        if speaker.late > 0.06 { out.append("\(Int(speaker.late * 1000)) ms to your ears, made up for") }
        return out.joined(separator: "\n")
    }

    // MARK: - the thread that makes the sound

    private func tell(_ fresh: Int, _ what: @escaping @MainActor (Engine) -> Void) {
        DispatchQueue.main.async { [self] in
            guard plan.with({ $0.fresh }) == fresh else { return } // something else is wanted by now
            MainActor.assumeIsolated { what(self) }
        }
    }

    /// Whether it plays, waits or stands still, said when it changes.
    private let was = Guarded((playing: false, busy: false))
    private var idle = true
    private func state() {
        let on = ring.isOpen && ring.ahead > 0, waits = ring.isOpen && !on && !idle
        let news = was.with { w -> Bool in if w == (on, waits) { return false }; w = (on, waits); return true }
        guard news else { return }
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated {
                playing = on
                busy = waits
                if on, let a = asked { startedIn = Int(Date().timeIntervalSince(a) * 1000); asked = nil; Store.log("play: started in \(startedIn) ms") }
                onState()
            }
        }
    }

    private func work() {
        let line = FrameLine(), stretch = Stretch(Int(Ring.RATE)), chain = Chain(Ring.RATE), block = Samples(Engine.BLOCK * 2)
        var fresh = 0, item: Item?
        /// How many samples of songs went into the line; from which of them on it's which song.
        var total = 0, parts: [(from: Int, item: Item, time: Double)] = []
        /// There's no more after what's in the line, and it's all been made; the song that starts at a place in the ring.
        var over = false, ended = false, failed = false, crossing: (at: Int, item: Item)?, plain = true
        let stop = { [self] () -> Bool in state(); return plan.with { $0.fresh } != fresh }

        func fail(_ e: Error, _ i: Item) {
            if case .stopped? = e as? Trouble { return }
            let e = e is TheEnd ? other("the file breaks off") : e
            // The next one can wait until it's its turn: then it's tried again, and what's wrong is said.
            if plan.with({ $0.now }) !== i { over = true; item = nil; return }
            failed = true
            tell(fresh) { $0.onTrouble(e) }
        }

        while true {
            autoreleasepool {
                let p = plan.value
                if p.fresh != fresh {
                    fresh = p.fresh
                    ring.clear()
                    marks.value = []
                    stretch.reset(); line.clear()
                    total = 0; over = false; ended = false; failed = false; crossing = nil
                    item = p.now
                    parts = item.map { [(0, $0, $0.from)] } ?? []
                    if let i = item, let s = i.sound { do { try s.seek(i.from) } catch { fail(error, i) } }
                }
                // What somebody waits to hear about.
                if let c = crossing, ring.read >= c.at {
                    crossing = nil
                    plan.with { p in p.now = c.item; p.taken = nil }
                    let long = c.item.sound?.seconds ?? 0
                    tell(fresh) { $0.onNext(c.item.song); if long > 1 { $0.onLength(long) } }
                    if ended { ring.watch(ring.end) }
                }
                if ended, crossing == nil, ring.read >= ring.end { ended = false; failed = true; tell(fresh) { $0.onEnded() } }
                idle = item == nil && !over || failed
                state()
                if failed || p.now == nil { ring.bell.wait(); return }

                // It ended, but there is a next one after all.
                if over, !ended, item == nil, let n = plan.with({ p -> Item? in guard p.taken == nil, let n = p.next, n.trouble == nil else { return nil }; p.taken = n; p.next = nil; return n }) { over = false; item = n; parts.append((total, n, 0)) }

                if let i = item, i.sound == nil {
                    let (source, trouble) = plan.with { _ in (i.source, i.trouble) }
                    if let trouble { return fail(trouble, i) }
                    guard let source else { _ = ring.bell.wait(timeout: .now() + 0.2); return }
                    if case .coming(let f) = source, i.from == 0, !f.canStart(Date().timeIntervalSince(i.asked)) {
                        // On a slow connection a lead is built up first, so it doesn't stop again right away.
                        if let e = f.failed { return fail(e, i) }
                        _ = ring.bell.wait(timeout: .now() + 0.004)
                        return
                    }
                    do {
                        let s = try Sounds.open(source, stop: stop)
                        if i.from > 0 { try s.seek(i.from) }
                        plan.with { _ in i.sound = s }
                        if plan.with({ $0.now }) === i, s.seconds > 1 { tell(fresh) { $0.onLength(s.seconds) } }
                    } catch { fail(error, i) }
                    return
                }

                let ahead = Double(ring.ahead) / Ring.RATE, goal = far ? 2.0 : 0.3
                if ended || ahead >= goal { _ = ring.bell.wait(timeout: ring.isOpen ? DispatchTime.now() + max(ahead - goal * 0.45, 0.02) : DispatchTime.distantFuture); return }

                let f = fx
                plain = abs(f.speed - 1) < 0.001 && abs(f.pitch - 1) < 0.001 && stretch.held(1, 1) == 0
                if let i = item, let s = i.sound, line.frames < (plain ? Engine.BLOCK : 9600) {
                    let had = line.frames
                    var more = false
                    do { more = try s.read(into: line) } catch { total += line.frames - had; return fail(error, i) }
                    total += line.frames - had
                    if !more {
                        // The end: on with the next one, right behind it.
                        let n = plan.with { p -> Item? in guard p.taken == nil, let n = p.next, n.trouble == nil else { return nil }; p.taken = n; p.next = nil; return n }
                        item = n
                        if let n { parts.append((total, n, 0)) } else { over = true }
                    }
                    if line.frames < (plain ? Engine.BLOCK : 9600), item != nil { return }
                }

                // Which song it is, and where in it, is worked out from how much of what went in has come out.
                let place = max(Double(total - line.frames) - stretch.held(f.speed, f.pitch), 0)
                let n = stretch.read(block.p, Engine.BLOCK * 2, f.speed, f.pitch, line, over: over)
                if n > 0, let k = parts.lastIndex(where: { Double($0.from) <= place + 1 }) {
                    let part = parts[k], at = ring.end
                    if k > 0 { parts.removeFirst(k); crossing = (at, part.item); ring.watch(at) }
                    chain.run(block.p, n, f, plan.with { _ in part.item.lufs })
                    let from = ring.read - Int(Ring.RATE)
                    marks.with { m in
                        if m.count > 32, m[16].at < from { m.removeFirst(16) }
                        m.append(Mark(at: at, item: part.item, time: part.time + max(place - Double(part.from), 0) / Ring.RATE, speed: f.speed))
                    }
                    ring.write(block.p, n / 2)
                } else if over { ended = true; if crossing == nil { ring.watch(ring.end) } }
                else { _ = ring.bell.wait(timeout: .now() + 0.01) }
            }
        }
    }
}

/// The phone's speaker, or whatever is connected.
private final class Speaker {
    private let ring: Ring
    private let line = DispatchQueue(label: "speaker", qos: .userInteractive)
    private var unit: AUAudioUnit?
    private var prepared = false
    private let pause: @MainActor () -> Void
    /// Something else took the sound away (a call), while it was playing.
    private var taken = false
    var pauseOnUnplug = true
    /// How long the sound takes to the ear, in seconds: next to nothing, or a quarter of a second to some headphones.
    private(set) var late = 0.0

    init(_ ring: Ring, _ pause: @escaping @MainActor () -> Void) {
        self.ring = ring
        self.pause = pause
        let n = NotificationCenter.default
        n.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [unowned self] in interrupted($0) }
        n.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [unowned self] a in
            measure()
            let why = (a.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            if why == .oldDeviceUnavailable, pauseOnUnplug, ring.isOpen { MainActor.assumeIsolated { self.pause() } }
        }
        n.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [unowned self] _ in
            line.async { [self] in unit = nil; prepared = false }
            if ring.isOpen { start() }
        }
    }

    private func measure() { let s = AVAudioSession.sharedInstance(); late = s.outputLatency }

    private func interrupted(_ n: Notification) {
        guard let kind = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init) else { return }
        if kind == .began {
            taken = ring.isOpen
            line.async { [self] in unit?.stopHardware() }
            if ring.isOpen { MainActor.assumeIsolated { pause() } }
        } else if taken {
            taken = false
            let o = AVAudioSession.InterruptionOptions(rawValue: n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            if o.contains(.shouldResume) { MainActor.assumeIsolated { Engine.shared.resume() } }
        }
    }

    private func make() throws -> AUAudioUnit {
        let d = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_RemoteIO, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        let u = try AUAudioUnit(componentDescription: d)
        guard let f = AVAudioFormat(standardFormatWithSampleRate: Ring.RATE, channels: 2) else { throw other("no sound format") }
        try u.inputBusses[0].setFormat(f)
        u.maximumFramesToRender = 4096
        let ring = ring
        var t = mach_timebase_info_data_t()
        mach_timebase_info(&t)
        let perFrame = 1e9 * Double(t.denom) / Double(t.numer) / Ring.RATE
        u.outputProvider = { _, when, n, _, list in
            let b = UnsafeMutableAudioBufferListPointer(list)
            guard b.count > 1, let l = b[0].mData?.assumingMemoryBound(to: Float.self), let r = b[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            ring.play(Int(n), l, r, when.pointee.mHostTime, UInt64(Double(n) * perFrame))
            return noErr
        }
        try u.allocateRenderResources()
        return u
    }

    func start() {
        line.async { [self] in
            let s = AVAudioSession.sharedInstance()
            do {
                if !prepared {
                    // (For music, which also may go to several speakers at once.)
                    do { try s.setCategory(.playback, mode: .default, policy: .longFormAudio) } catch { try s.setCategory(.playback) }
                    try? s.setPreferredSampleRate(Ring.RATE)
                    prepared = true
                }
                try s.setActive(true)
                let u = try unit ?? make()
                unit = u
                if !u.isRunning { try u.startHardware() }
            } catch {
                Store.log("speaker: \(error)")
                unit = nil
                prepared = false
            }
            DispatchQueue.main.async { [self] in measure() }
        }
    }
    /// Nothing plays: a moment later the speaker is let go of.
    func rest() { line.asyncAfter(deadline: .now() + 3) { [self] in if !ring.isOpen { unit?.stopHardware() } } }
}
