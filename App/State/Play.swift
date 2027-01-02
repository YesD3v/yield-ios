// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation
import Observation

enum Repeat: Int { case off, all, one }

/// What was set for one song only.
struct SongPref {
    var title: String, artist: String
    var sound: Sound?
    /// How much later its lyrics show, in milliseconds.
    var shift = 0
    /// Where its lyrics are from.
    var from: String?
    var isEmpty: Bool { sound == nil && shift == 0 && from == nil }
    var json: Json { obj(["Title": title, "Artist": artist, "Sound": sound?.json, "LyricsShift": shift, "LyricsFrom": from]) }
    static func read(_ j: Json) -> SongPref { SongPref(title: j["Title"].str ?? "", artist: j["Artist"].str ?? "", sound: j["Sound"].there.map(Sound.read), shift: j["LyricsShift"].int ?? 0, from: j["LyricsFrom"].str) }
}

/// The queue, and what's playing.
@MainActor let deck = Play()

@MainActor @Observable final class Play {
    /// The list that plays, the order it does in, and how far along that is.
    @ObservationIgnored private var list: [Track] = []
    @ObservationIgnored private var order: [Int] = []
    @ObservationIgnored private var at = -1
    /// What was queued by hand: it goes first.
    @ObservationIgnored private var queued: [Track] = []
    @ObservationIgnored private var before: [Track] = []
    /// Songs smart shuffle mixed in.
    @ObservationIgnored private var picks = Set<String>()
    /// From here on, the list's songs were found for you.
    @ObservationIgnored private var pickedFrom = Int.max
    /// Goes up with every new list, so that what comes back late for an old one isn't used.
    @ObservationIgnored private var listNumber = 0
    @ObservationIgnored private var exhausted = false
    @ObservationIgnored private var finding: Task<Void, Never>?
    @ObservationIgnored private var wanted = false
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var tries = 0
    @ObservationIgnored private var again = false
    @ObservationIgnored private var heardOne: Track?
    @ObservationIgnored private var resumeAt = 0.0
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var broken = false

    private(set) var current: Track?
    private(set) var playing = false
    /// It's being fetched.
    private(set) var busy = false
    private(set) var length = 0.0
    private(set) var shuffle = false
    /// It came with a list's own shuffle button, so it's for that list only. The player's button leaves it on for every list.
    @ObservationIgnored private var shuffleOnce = false
    private(set) var smart = false
    private(set) var repeats = Repeat.off
    /// Goes up whenever what comes next changes.
    private(set) var version = 0
    /// Songs like the playing one are being looked for, for after it.
    private(set) var looking = false
    private(set) var sleepAt: Date?
    /// Pause when this song is over.
    var sleepAfter = false
    /// Goes up with every jump to another place in the song.
    private(set) var jumps = 0

    private var prefs: [String: SongPref] = [:]
    var pref: SongPref? { pref(of: current) }
    func pref(of t: Track?) -> SongPref? { t.flatMap { prefs[$0.key] } }
    @ObservationIgnored private let engine = Engine.shared

    init() {
        engine.onNext = { [unowned self] in movedOn(to: $0) }
        engine.onEnded = { [unowned self] in ended() }
        engine.onTrouble = { [unowned self] in trouble($0) }
        engine.onState = { [unowned self] in state() }
        engine.onLength = { [unowned self] in learned($0) }
    }

    var position: Double { loaded && engine.isLoaded ? engine.position : resumeAt }
    var buffered: Double { loaded ? engine.buffered : 0 }
    /// Where the song is when a picture that's being drawn is seen: worked out for that moment, not for whenever there was time to draw it.
    func position(at date: Date) -> Double { playing ? position + date.timeIntervalSinceNow.clamped(-0.05, 0.05) * soundNow.speed : position }

    // MARK: - starting something

    /// Why a song doesn't play, and where that can be changed.
    private func sayAi() { app.offer("\(t("Made with AI, so it doesn't play"))  ·  \(t("Settings"))") { app.go(.setting("taste"), name: t("Recommendations")) } }
    /// Whether a song that was tapped doesn't play, and then it's said why.
    func staysSilent(_ s: Track) -> Bool { let no = Ai.hides(s); if no { sayAi() }; return no }
    /// The songs that play: made with AI, they're passed over.
    private func withoutAi(_ songs: [Track]) -> [Track] {
        if !Ai.hidesAny { return songs }
        let left = songs.filter { !Ai.hides($0) }
        if left.isEmpty, !songs.isEmpty { sayAi() }
        return left
    }
    /// The song that has only just started turns out to be made with AI: on to the next one, or it's quiet. (One that's been on for a while may end.)
    func passOver() { if let c = current, playing, position < 15, Ai.hides(c) { giveWay() } }
    private func giveWay() { sayAi(); if let n = peek, !Ai.hides(n) { skip(byHand: true) } else { stopHere() } }

    /// Starts a list of songs; nil lets shuffle pick the first. `picked`: it was found for you.
    func list(_ all: [Track], _ start: Int?, picked: Bool = false) {
        let songs = withoutAi(all)
        if songs.isEmpty { return }
        let from = start.map { i in songs.count == all.count ? i : { $0 < songs.count ? $0 : 0 }(all.prefix(max(i, 0)).filter { !Ai.hides($0) }.count) }
        // A song was picked out of a list: what's under it comes next.
        if from != nil, shuffleOnce { shuffle = false; smart = false; shuffleOnce = false }
        list = songs
        listNumber += 1
        queued = []
        picks = []
        pickedFrom = picked ? 1 : .max
        exhausted = false
        let first = from.map { min(max($0, 0), songs.count - 1) } ?? (shuffle ? fresh(Array(songs.indices))[0] : 0)
        arrange(first)
        self.start(list[first], 0, false)
        if smart, shuffle, !picked { mixIn() }
    }

    /// A song in a list was tapped: what that does is up to Settings.
    func tapped(_ songs: [Track], _ at: Int) {
        guard let s = songs[safe: at], !staysSilent(s) else { return }
        Yt.knock()
        switch app.set.tapSong { case "only": list([s], 0, picked: true); case "next": queue([s], next: true); case "queue": queue([s], next: false); default: list(songs, at) }
    }

    func all(_ songs: [Track], shuffled: Bool) {
        if !shuffled { if !smart { shuffle = false } } else if !shuffle { shuffle = true; shuffleOnce = true }
        list(songs, shuffle ? nil : 0)
    }

    private func arrange(_ first: Int) {
        if !shuffle { order = Array(list.indices); at = first; return }
        order = [first] + fresh(list.indices.filter { $0 != first })
        at = 0
    }

    /// Shuffle that remembers: every song gets a random draw plus a head start for how long ago it was last heard, so a big playlist doesn't keep repeating the same ones.
    private func fresh(_ which: [Int]) -> [Int] {
        var seen: [String: Int] = [:], n = 0
        if app.set.taste.freshShuffle { for k in before.map(\.key) + app.heard.lazy.filter({ $0.seconds >= 10 }).map(\.key) { if seen[k] == nil { seen[k] = n }; n += 1 } }
        let span = Double(n) + 1
        return which.map { ((seen[list[$0].key].map { Double($0) / span } ?? 1) + Double.random(in: 0..<0.6), $0) }.sorted { $0.0 > $1.0 }.map(\.1)
    }

    /// The song that starts came on by itself (the next one, or the same once more): nobody tapped on it.
    @ObservationIgnored private var byItself = false
    @ObservationIgnored private var came = false
    func start(_ t: Track, _ from: Double, _ paused: Bool) {
        came = byItself
        byItself = false
        record()
        broken = false
        engine.play(t, from: from, paused: paused)
        took(t, from)
    }

    /// Another song is the one that plays now.
    private func took(_ t: Track, _ from: Double) {
        finding?.cancel()
        finding = nil
        wanted = false
        looking = false
        if let c = current, c !== t { before.removeAll { $0.key == c.key }; before.insert(c, at: 0); if before.count > 50 { before.removeLast() }; again = false }
        current = t
        heardOne = t
        loaded = true
        resumeAt = from
        length = t.duration
        busy = engine.busy
        songSound()
        version += 1
        if !stage.isFar { verses.load(t, t.duration) }
        saveSoon()
        next()
        if endsHere { findMore() }
    }

    @ObservationIgnored private var nextJob: Task<Void, Never>?
    /// What comes after this one is handed to the player, so it starts without a gap; its download starts a little later.
    private func next() {
        if !loaded { return }
        let n = peek, c = current
        nextJob?.cancel()
        if let n { Yt.warm(n) }
        nextJob = app.later(1.2) { [self] in
            engine.next(repeats == .one ? c : peek)
            Yt.nowPlaying([c, n].compactMap { $0.flatMap(Yt.known) })
            for s in coming(4).map(\.song).reversed() + [c].compactMap({ $0 }) { Ai.look(s, false) }
            if let c, c.localPath == nil, let id = Yt.known(c) { Cache.remember(id, c) }
        }
    }

    // MARK: - the queue

    private func changed() { version += 1; saveSoon(); next(); sync.shown() }

    struct Coming: Identifiable, Hashable { let song: Track; let queued: Bool; let at: Int; var id: String { "\(queued ? "q" : "l")\(at) \(song.key)" } }
    /// What's coming: first what you queued, then the list.
    func coming(_ most: Int = .max) -> [Coming] {
        _ = version
        var out = queued.prefix(most).enumerated().map { Coming(song: $1, queued: true, at: $0) }
        for p in (at + 1)..<max(order.count, at + 1) { if out.count >= most { break }; out.append(Coming(song: list[order[p]], queued: false, at: p)) }
        return out
    }
    var history: [Track] { _ = version; return before }
    /// Whether what comes next was found for you, rather than in a list you played.
    func isFound(_ c: Coming) -> Bool { !c.queued && (order[safe: c.at] ?? 0) >= pickedFrom }
    func isPick(_ t: Track) -> Bool { picks.contains(t.key) }
    private var comingCount: Int { queued.count + max(order.count - at - 1, 0) }
    private var peek: Track? { queued.first ?? (order[safe: at + 1] ?? (repeats == .all ? order.first : nil)).map { list[$0] } }

    func queue(_ all: [Track], next: Bool) {
        let songs = withoutAi(all)
        if songs.isEmpty { return }
        let what = songs.count == 1 ? "“\(songs[0].title)”" : tf("{0} songs", songs.count)
        if next { queued.insert(contentsOf: songs, at: 0) } else { queued += songs }
        app.done(tf(next ? "{0} plays next" : "Queued {0}", what))
        if current == nil { skip(byHand: true) } else { changed() }
    }

    func play(_ c: Coming) {
        if c.queued { if c.at < queued.count { start(queued.remove(at: c.at), 0, false) } } else if let i = order[safe: c.at] { at = c.at; start(list[i], 0, false) }
    }

    func takeOut(_ c: Coming) {
        if c.queued {
            guard c.at < queued.count else { return }
            let s = queued.remove(at: c.at)
            changed()
            app.offer(tf("“{0}” is out of the queue. Undo?", s.title)) { [self] in queued.insert(s, at: min(c.at, queued.count)); changed() }
        } else {
            guard c.at > at, c.at < order.count else { return }
            let i = order.remove(at: c.at), of = listNumber
            changed()
            app.offer(tf("“{0}” is out of the queue. Undo?", list[i].title)) { [self] in if listNumber == of { order.insert(i, at: c.at.clamped(at + 1, order.count)); changed() } }
        }
    }

    /// Moves a row of what's coming. Everything up to the last song you queued becomes your queue; the list's songs after that stay the list's, in their new order.
    func move(_ from: Int, _ to: Int) {
        var shown = coming()
        guard shown.indices.contains(from), shown.indices.contains(to), from != to else { return }
        shown.insert(shown.remove(at: from), at: to)
        let last = (shown.lastIndex { $0.queued } ?? -1) + 1
        let rest = shown[last...].map { order[$0.at] }
        queued = shown[..<last].map(\.song)
        order = Array(order.prefix(at + 1)) + rest
        changed()
    }

    /// Songs turned down leave the queue too, if they were picked and not chosen by you. What's made with AI and hidden leaves it in any case: it doesn't play.
    func dropTurnedDown(_ r: Not.Rules) {
        let now = at, n = order.count + queued.count
        queued.removeAll { Ai.hides($0) }
        var stay: [Int] = []
        for (p, i) in order.enumerated() {
            let s = list[i], ok = p < now || i < pickedFrom && !isPick(s) || !r.song(s) && !(app.set.taste.useSkips && Habits.now.out(s))
            if p == now || ok && !Ai.hides(s) { stay.append(i) } else if p < now { at -= 1 }
        }
        order = stay
        if order.count + queued.count != n { changed() }
    }

    func clear() {
        let q = queued, rest = Array(order.dropFirst(at + 1)), of = listNumber
        queued = []
        order = Array(order.prefix(at + 1))
        changed()
        app.offer(t("The queue is empty. Undo?")) { [self] in queued = q; if listNumber == of { order += rest }; changed() }
    }

    /// Off, shuffle, smart shuffle (songs like the list's mixed in), off again.
    func toggleShuffle() {
        if shuffle, !smart, app.set.taste.smartShuffle {
            smart = true
            app.done(t("Smart shuffle: songs like these are mixed in"))
            mixIn()
            return shown()
        }
        let now = order[safe: max(at, 0)].map { list[$0] }
        if smart {
            smart = false
            if !picks.isEmpty { let p = picks; picks = []; list = list.filter { !p.contains($0.key) || $0.key == now?.key }; listNumber += 1 }
        }
        shuffle.toggle()
        if !list.isEmpty { arrange(list.firstIndex { $0.key == now?.key } ?? 0) }
        changed()
        shown()
    }

    /// One in a few songs to come is one like the list's own.
    private func mixIn() {
        let seeds = Array(list.filter { $0.localPath == nil }.shuffled().prefix(4)), of = listNumber
        let known = Set(list.map { squash(cleanTitle($0.title)) }), rules = app.set.taste
        app.work({ () -> [Track] in
            var out: [Track] = []
            for s in seeds { if let id = try? await Yt.videoId(s), let r = try? await Ytm.radio(id, nil, 40) { out += r } }
            return out.filter { !known.contains(squash(cleanTitle($0.title))) && rules.allows($0) }.unique(\.key).shuffled()
        }) { [self] r in
            var found = ((try? r.get()) ?? [])[...]
            if !smart || listNumber != of || found.isEmpty { return }
            let ahead = order.dropFirst(at + 1), every = rules.smartEvery.clamped(2, 4)
            order = Array(order.prefix(at + 1))
            for (n, i) in ahead.enumerated() {
                if n % every == every - 1, let s = found.popFirst() { picks.insert(s.key); list.append(s); order.append(list.count - 1) }
                order.append(i)
            }
            changed()
        }
    }

    func cycleRepeat() {
        repeats = Repeat(rawValue: (repeats.rawValue + 1) % 3)!
        changed()
        shown()
    }
    func set(repeat r: Repeat) { repeats = r; changed(); shown() }

    // MARK: - on to the next

    /// Whether nothing comes after the playing song, so songs like it are wanted.
    private var endsHere: Bool { app.set.taste.keepPlaying && !exhausted && repeats == .off && comingCount == 0 && !app.cutOff }

    func skip(byHand: Bool) {
        if sleepAfter, !byHand { sleepAfter = false; return stopHere() }
        if !queued.isEmpty { byItself = true; return start(queued.removeFirst(), 0, false) }
        if order.isEmpty { return }
        if at + 1 < order.count { at += 1 }
        else if repeats == .all { at = 0 }
        else if app.set.taste.keepPlaying, !exhausted, !app.cutOff { wanted = true; busy = true; if finding == nil { findMore() }; return }
        else if byHand { at = 0 }
        else { return stopHere() }
        let s = list[order[at]]
        if staysSilent(s) { return stopHere() } // (only the one that just played was left)
        byItself = true
        start(s, 0, false)
    }

    private func stopHere() { resumeAt = 0; loaded = false; engine.stop(); busy = false; playing = false; shown() }

    /// Finds songs like the playing one, for after it.
    private func findMore() {
        guard let s = current else { return }
        looking = true
        let known = Set((list + before + [s]).map { squash(cleanTitle($0.title)) }), rules = app.set.taste
        finding = app.work({ try await Ytm.radio(Yt.videoId(s), nil, 60).dropFirst().filter { rules.allows($0) && !known.contains(squash(cleanTitle($0.title))) } }) { [self] r in
            looking = false
            finding = nil
            let found = (try? r.get()) ?? []
            exhausted = found.isEmpty
            pickedFrom = min(pickedFrom, list.count)
            for f in found { list.append(f); order.append(list.count - 1) }
            if wanted { wanted = false; skip(byHand: false) } else { changed() }
        }
    }

    func previous() {
        if position > 3 || order.isEmpty { return seek(0) }
        at = at > 0 ? at - 1 : order.count - 1
        start(list[order[at]], 0, false)
    }

    func toggle() {
        guard let c = current else { return }
        if !loaded, Ai.hides(c) { return giveWay() }
        Yt.knock()
        if !loaded || !engine.isLoaded || broken { return start(c, broken ? position : resumeAt, false) }
        if engine.wants { engine.pause() } else { engine.resume() }
        saveSoon()
    }
    func resume() { if !engine.wants || !loaded { toggle() } }
    func pause() { if engine.wants { engine.pause() } }

    func seek(_ to: Double) {
        if !loaded { resumeAt = max(to, 0) } else { engine.seek(to) }
        jumps += 1
        saveSoon()
        shown()
    }

    func radio(_ s: Track) {
        let n = app.working(tf("Starting a radio from “{0}”", s.title)), rules = app.set.taste
        app.work({ let id = try await Yt.videoId(s); return [s] + (try await Ytm.radio(id, nil, 100).filter { $0.youtubeId != id && rules.allows($0) }) }) { [self] r in
            app.drop(n)
            switch r { case .success(let l): stage.list(l, 0, picked: true); case .failure(let e): app.fail(t("Couldn't start the radio"), e) }
        }
    }
    func artistMix(_ r: RadioSeed) {
        app.work({ try await Ytm.radio(r.video, r.list, 100) }) { g in switch g { case .success(let l): stage.list(l, 0, picked: true); case .failure(let e): app.fail(t("Couldn't start the radio"), e) } }
    }

    // MARK: - what the player says

    private func state() {
        playing = engine.playing && engine.wants
        busy = engine.busy && loaded && !broken || wanted
        if playing { failures = 0; tries = 0; keepPlace() } else { saveSoon() }
        shown()
    }

    private func learned(_ seconds: Double) {
        if seconds > 1 { length = seconds }
        if let c = current, !stage.isFar { verses.load(c, seconds) }
        shown()
    }

    /// The next song took over by itself.
    private func movedOn(to t: Track) {
        record(whole: true)
        if repeats == .one { if let c = current { took(c, 0) }; return }
        if sleepAfter { sleepAfter = false; pause() }
        if queued.first?.key == t.key { queued.removeFirst() } else if at + 1 < order.count { at += 1 } else { at = 0 }
        came = true
        took(t, 0)
        shown()
    }

    private func ended() {
        record(whole: true)
        if repeats == .one, let c = current { start(c, 0, false) } else { skip(byHand: false) }
    }

    private static let WAITS = [4.0, 9, 20]
    private func trouble(_ e: Error) {
        guard let s = current else { return }
        Store.log("play: \(s.title): \(said(e))")
        let here = position
        broken = true
        // This one is over: it's the next that didn't come. That one gets its own tries, and is the one that's named.
        if length > 0, here > length - 1.5, repeats != .one, comingCount > 0 || repeats == .all { record(whole: true); return skip(byHand: false) }
        if (e as? Trouble)?.isDown == true || app.cutOff {
            // Every other song from the internet would fail the same way. This one is tried a few times, then it's on to what's on this phone.
            Net.doubt()
            tries += 1
            if tries > 3 || Net.offline { tries = 0; return goOnHere() }
            let n = app.working(tf("No internet, trying again ({0} of {1})", tries, 3))
            app.later(1.2 * Double(tries)) { [self] in app.drop(n); if current === s, broken { start(s, here, !engine.wants) } }
            return
        }
        if case .refused? = e as? Trouble {
            // It's not this song: every other one would be refused just as well. That's usually over in a moment.
            if tries >= Play.WAITS.count { tries = 0; busy = false; engine.pause(); return app.fail(tf("Couldn't fetch “{0}”", s.title), e) }
            let n = app.working(tf("YouTube is refusing right now, trying again ({0} of {1})", tries + 1, Play.WAITS.count))
            let wait = Play.WAITS[tries]
            tries += 1
            app.later(wait) { [self] in app.drop(n); if current === s, broken, engine.wants { start(s, here, false) } }
            return
        }
        if case .noSearch? = e as? Trouble { return noSearch(s) }
        // It broke off in the middle: fetched again and continued from there, once.
        if !again, here > 1 { again = true; return start(s, here, false) }
        failures += 1
        if failures >= 5 { failures = 0; busy = false; engine.pause(); return app.fail(t("5 songs in a row couldn't be fetched, so playback stopped"), e) }
        app.fail(tf("Couldn't fetch “{0}”", s.title), e)
        app.later(0.8) { [self] in if current === s, broken { skip(byHand: false) } }
    }

    /// Only searches are turned away: songs that were looked up before still play. A list goes on with those by itself, and a song that was tapped
    /// is tried again later.
    private func noSearch(_ s: Track) {
        if came, let n = nextKnown() {
            if Date().timeIntervalSince(toldKnown) > 600 { toldKnown = Date(); app.tell(t("YouTube takes no searches right now, so it goes on with songs Yield knows already")) }
            byItself = true
            return start(n, 0, false)
        }
        let rest = Questions.rests, minutes = max(Int((rest / 60).rounded(.up)), 1)
        let words = minutes == 1 ? t("YouTube is turning this connection away. Trying again in a minute") : tf("YouTube is turning this connection away. Trying again in {0} minutes", minutes)
        busy = false
        if queued.contains(where: stillPlays) || order.contains(where: { stillPlays(list[$0]) }) {
            app.offer(words) { [self] in if let n = nextKnown() { byItself = true; start(n, 0, false) } }
        } else { app.tell(words) }
        app.later(rest + 1) { [self] in if current === s, broken, engine.wants { byItself = true; start(s, 0, false) } }
    }
    @ObservationIgnored private var toldKnown = Date.distantPast
    private func stillPlays(_ t: Track) -> Bool { app.isHere(t) || !Yt.turnedAway && Yt.known(t) != nil }
    /// The next song that needs no search; the list goes on from there.
    private func nextKnown() -> Track? {
        if let q = queued.firstIndex(where: stillPlays) { return queued.remove(at: q) }
        let after = Array(order.indices.dropFirst(at + 1)) + (repeats == .all ? Array(order.indices.prefix(at + 1)) : [])
        guard let o = after.first(where: { stillPlays(list[order[$0]]) }) else { return nil }
        at = o
        return list[order[o]]
    }

    @ObservationIgnored private var stranded = false
    /// Without the internet: on with what's on this phone, and if that's nothing, everything stops.
    private func goOnHere() {
        stranded = true
        if let q = queued.firstIndex(where: app.isHere) { app.tell(t("No internet, so on to songs that are on this phone")); return start(queued.remove(at: q), 0, false) }
        if let o = ((at + 1)..<max(order.count, at + 1)).first(where: { app.isHere(list[order[$0]]) }) { at = o; app.tell(t("No internet, so on to songs that are on this phone")); return start(list[order[o]], 0, false) }
        busy = false
        engine.pause()
        app.fail(t("No internet, and nothing else in the queue is on this phone. Paused"))
    }
    func missed() { if stranded { stranded = false; app.done(t("Back online")) }; verses.missed() }

    // MARK: - sound

    /// The sound this song has: its own, or the one for every song.
    var ownSound: Sound? { pref?.sound }
    var soundNow: Sound { ownSound ?? app.set.sound }
    func sound() {
        engine.fx = app.set.fx(ownSound)
        engine.pauseOnUnplug = app.set.pauseOnUnplug
        shown()
    }
    private func songSound() {
        sound()
        guard let c = current else { return }
        if let l = Yt.loudness(of: c) { engine.know(l, of: c) } else { app.later(1.5) { [self] in if current === c { engine.know(Yt.loudness(of: c), of: c) } } }
    }
    func change(_ f: (inout Sound) -> Void) {
        if var own = ownSound { f(&own); pref { $0.sound = own }; sound() } else { app.change { f(&$0.sound) } }
    }
    func own(sound on: Bool) { let now = app.set.sound; pref { $0.sound = on ? now : nil }; sound() }

    func pref(_ f: (inout SongPref) -> Void) { pref(of: current, f) }
    func pref(of t: Track?, _ f: (inout SongPref) -> Void) {
        guard let c = t else { return }
        var new = prefs[c.key] ?? SongPref(title: c.title, artist: c.artist)
        f(&new)
        prefs[c.key] = new.isEmpty ? nil : new
        savePrefs()
    }
    private func savePrefs() { let all = prefsJson; Store.save("songs.json") { all } }
    var prefsJson: Json { .object(.init(prefs.map(\.key), prefs.map(\.value.json))) }
    private static func read(_ j: Json) -> [String: SongPref] { Dictionary(j.map.map { ($0.key, SongPref.read($0.value)) }.filter { !$0.1.isEmpty }, uniquingKeysWith: { $1 }) }
    /// What was set for single songs on another device. What's set here stays.
    func bring(prefs j: Json) { prefs = Play.read(j).merging(prefs) { $1 }; savePrefs(); sound() }
    func put(prefs j: Json) { prefs = Play.read(j); savePrefs(); sound() }

    // MARK: - sleep

    @ObservationIgnored private var sleepJob: Task<Void, Never>?
    func sleep(_ minutes: Int?) {
        sleepJob?.cancel()
        sleepAt = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
        if let minutes { sleepJob = app.later(Double(minutes) * 60) { [self] in sleepAt = nil; pause(); app.tell(t("Sleep timer: paused")) } }
    }

    // MARK: - what was listened to, and where it stood

    private func record(whole: Bool = false) {
        guard let s = heardOne else { return }
        heardOne = nil
        let p = whole ? length : position
        if p < 1 { return }
        let part = length > 0 ? (p / length).clamped(0, 1) : 0
        app.heard = Array(([Listen(key: s.key, spotifyId: s.spotifyId, title: s.title, artist: s.artist, image: Links.cover(s), at: Store.now(), fraction: part, seconds: p.rounded())] + app.heard).prefix(2000))
        let all = app.heard
        Store.save("listening.json") { all.json }
        stats.add(s, p, part)
        if let l = all.first { sync.played(l) }
        app.learnHabits()
    }

    /// Where the song is, is remembered every few seconds, so it goes on from there whatever happens.
    @ObservationIgnored private var placing: Task<Void, Never>?
    private func keepPlace() {
        if placing != nil { return }
        placing = Task { [self] in
            while playing { try? await Task.sleep(for: .seconds(12)); if playing { save() } }
            placing = nil
        }
    }

    @ObservationIgnored private var saving: Task<Void, Never>?
    private func saveSoon() { if saving == nil { saving = app.later(1.5) { [self] in saving = nil; save() } } }
    func save() {
        guard let c = current else { return }
        let l = list, o = order, a = at, q = queued, b = before, pos = position, sh = shuffle, once = shuffleOnce, sm = smart, re = repeats.rawValue
        let pk = picks.isEmpty ? [] : list.indices.filter { picks.contains(list[$0].key) }
        Store.save("session.json") {
            obj(["Context": l, "Order": o, "OrderPos": a, "UpNext": q, "History": b, "Current": c, "PositionSeconds": pos, "Shuffle": sh, "ShuffleOnce": once, "SmartShuffle": sm, "Picks": pk, "Repeat": re])
        }
    }

    func restore(_ j: Json) {
        prefs = Dictionary(Store.load("songs.json").map.map { ($0.key, SongPref.read($0.value)) }, uniquingKeysWith: { $1 })
        guard let c = j["Current"].there.map({ Track($0) }) else { return }
        list = Track.list(j["Context"])
        let o = j["Order"].list.compactMap(\.int)
        order = o.allSatisfy(list.indices.contains) ? o : Array(list.indices)
        at = (j["OrderPos"].int ?? 0).clamped(-1, max(order.count - 1, -1))
        queued = Track.list(j["UpNext"])
        before = Track.list(j["History"])
        picks = Set(j["Picks"].list.compactMap { $0.int.flatMap { list[safe: $0]?.key } })
        shuffle = j["Shuffle"].bool ?? false
        smart = shuffle && j["SmartShuffle"].bool ?? false
        // (Up to 2027.1.1 it wasn't said where it came from, and it stayed on for good.)
        shuffleOnce = shuffle && j["ShuffleOnce"].bool ?? !smart
        repeats = Repeat(rawValue: (j["Repeat"].int ?? 0).clamped(0, 2))!
        resumeAt = j["PositionSeconds"].num ?? 0
        length = c.duration
        current = c
        dropTurnedDown(Not.rules)
        version += 1
        if !stage.isFar { verses.load(c, c.duration) }
        Yt.warm(c, whole: true) // so pressing play starts at once
        shown()
    }

    /// The lock screen shows what changed.
    func shown() { lockScreen.refresh(); sync.shown() }
}

/// How much was listened to.
@MainActor let stats = Stats()
@MainActor @Observable final class Stats {
    private(set) var since = ""
    private(set) var seconds = 0.0
    private(set) var plays = 0
    private(set) var songs = Set<String>()
    @ObservationIgnored private var isOpen = false
    func open() {
        if isOpen { return }
        isOpen = true
        let j = Store.load("listening-stats.json")
        since = j["Since"].str ?? ""; seconds = j["Seconds"].num ?? 0; plays = j["Plays"].int ?? 0; songs = Set(j["Songs"].strings)
    }
    func add(_ t: Track, _ at: Double, _ part: Double) {
        open()
        if since.isEmpty { since = Store.now() }
        seconds += at
        if at >= 30 || part >= 0.5 { plays += 1; songs.insert(t.key) }
        save()
    }
    private func save() { let now = json; Store.save("listening-stats.json") { now } }
    var json: Json { open(); return obj(["Since": since, "Seconds": seconds, "Plays": plays, "Songs": Array(songs)]) }
    /// What was heard on another device. (The larger of the two: the same can come twice.)
    func bring(_ j: Json) {
        open()
        seconds = max(seconds, j["Seconds"].num ?? 0)
        plays = max(plays, j["Plays"].int ?? 0)
        if let s = j["Since"].str, !s.isEmpty, since.isEmpty || s < since { since = s }
        songs.formUnion(j["Songs"].strings)
        save()
    }
    /// Songs that were heard on another device. `count`: their time isn't in here yet.
    func add(all: [Listen], count: Bool) {
        open()
        for l in all {
            if count { seconds += l.seconds.clamped(0, 86_400) }
            if l.seconds >= 30 || l.fraction >= 0.5 { if count { plays += 1 }; songs.insert(l.key) }
        }
        save()
    }
    func atLeast(_ seconds: Double, _ plays: Int, _ since: String) {
        open()
        self.seconds = max(self.seconds, seconds)
        self.plays = max(self.plays, plays)
        if since.count >= 10, self.since.isEmpty || since < self.since { self.since = since }
        save()
    }
    func put(_ j: Json) { open(); since = j["Since"].str ?? ""; seconds = j["Seconds"].num ?? 0; plays = j["Plays"].int ?? 0; songs = Set(j["Songs"].strings); save() }
}

/// The lyrics of what's playing.
@MainActor let verses = Verses()
@MainActor @Observable final class Verses {
    private(set) var all: [Lyrics] = []
    private(set) var pick = 0
    private(set) var busy = false
    private(set) var translated: [String] = []
    private(set) var translating = false
    @ObservationIgnored private var of = ""
    @ObservationIgnored private var ofLength = 0.0
    @ObservationIgnored private var down = false
    @ObservationIgnored private var job: Task<Void, Never>?

    var now: Lyrics? { all[safe: pick] }
    var lines: [Line] { now?.lines ?? [] }

    func load(_ t: Track, _ length: Double) {
        if of == t.key, length < 1 || abs(ofLength - length) <= 1, !down { return }
        let same = of == t.key, key = t.key
        of = key
        ofLength = length
        job?.cancel()
        if !same { all = []; pick = 0; translated = [] }
        if length < 1 { busy = true; return } // (how long it is comes with the song)
        busy = all.isEmpty
        down = false
        let mine = t.localPath != nil || Offline.has(key)
        job = app.work({ () -> [Lyrics] in
            let video = Net.gone ? Yt.known(t) : try? await Yt.videoId(t)
            if mine, let k = LyricsFinder.kept(t) { return k }
            let found = try await LyricsFinder.fetch(t, length, video) { first in DispatchQueue.main.async { MainActor.assumeIsolated { if verses.of == key, verses.all.isEmpty { verses.all = [first]; verses.busy = false } } } }
            if mine { LyricsFinder.keep(t, found) }
            return found
        }) { [self] r in
            if of != key { return }
            busy = false
            switch r {
            case .success(let l): if !l.isEmpty || all.isEmpty { all = l; choose(); translate() }
            case .failure(let e):
                if case .stopped? = e as? Trouble { return }
                down = (e as? Trouble)?.isDown == true
                if down { Net.doubt() } else { of = "" }
                Store.log("lyrics: \(said(e))")
            }
        }
    }
    func missed() { if down, let c = stage.current { load(c, stage.length) } }
    #if DEBUG
    /// For pictures: they're being looked for.
    func pretendWaiting() { forget(); busy = true }
    /// And: nobody sings for these seconds.
    func pretendPause(_ from: Double, _ to: Double) { if let l = now { all[pick] = Lyrics(from: l.from, kind: l.kind, lines: l.lines.filter { ($0.time ?? 0) < from } + [.pause(from, to)]) } }
    #endif
    /// Nothing is on.
    func forget() { job?.cancel(); of = ""; all = []; pick = 0; translated = []; busy = false; down = false }

    /// Which of the lyrics found show: this song's own choice, else the place Settings says to look first.
    private func choose() { let want = deck.pref(of: stage.current)?.from ?? app.set.lyricsFirst; pick = all.firstIndex { $0.source == want } ?? 0 }
    func choose(_ at: Int) { pick = at; let from = all[safe: at]?.source; deck.pref(of: stage.current) { $0.from = from }; translate() }

    var shift: Double { Double(deck.pref(of: stage.current)?.shift ?? 0) / 1000 }
    /// Where the lyrics are at that moment: where the song is, or where the finger holds it.
    func clock(_ date: Date) -> Double { (app.scrub ?? stage.position(at: date)) - shift }
    func shift(_ by: Double) { deck.pref(of: stage.current) { $0.shift = by == 0 ? 0 : $0.shift + Int((by * 1000).rounded()) } }

    /// `asked`: somebody just switched it on, so they're told when there's nothing to translate.
    func translate(asked: Bool = false) {
        translated = []
        translating = false
        if !app.set.translateLyrics { return }
        let texts = lines.map(\.text)
        if texts.isEmpty { return }
        let key = of, p = pick, to = app.set.translateTo
        translating = true
        app.work({ try await LyricsFinder.translate(texts, to) }) { [self] r in
            if of != key || pick != p { return }
            translating = false
            translated = ((try? r.get()) ?? []).enumerated().map { i, s in squash(s) == squash(texts[safe: i] ?? "") ? "" : s }
            if !asked { return }
            let language = Lang.all.first { $0.0 == to }?.1 ?? to
            if case .failure(let e) = r { app.fail(t("Couldn't translate the lyrics"), e) }
            else if translated.filter({ !$0.isEmpty }).count < translated.count / 5 { app.offer("\(tf("These lyrics are in {0} already", language))  ·  \(t("Pick another language"))") { app.sheet = .words } }
        }
    }
}
