// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import BackgroundTasks
import Observation
import UIKit

/// Whether a page's songs are downloaded, or on their way.
enum Got { case none, busy, paused, all }

/// Downloading songs to play without the internet: one queue for all of it, with one notice that fills up as it goes.
@MainActor let loads = Downloads()
@MainActor @Observable final class Downloads {
    private static let AT_ONCE = 3 // quick enough, and YouTube doesn't mind
    private static let GIVE_UP_AFTER = 5 // failures in a row: it's the connection, not the songs

    @ObservationIgnored private var queue: [Track] = []
    /// How far along each one is.
    private(set) var active: [String: Double] = [:]
    @ObservationIgnored private var pending = Set<String>()
    @ObservationIgnored private var retry: [Track] = []
    @ObservationIgnored private var name: String?
    @ObservationIgnored private var single = false
    @ObservationIgnored private var total = 0
    @ObservationIgnored private var finished = 0
    @ObservationIgnored private var failed = 0
    @ObservationIgnored private var inARow = 0
    @ObservationIgnored private var workers = 0
    @ObservationIgnored private var number = 0
    @ObservationIgnored private var why: Error?
    private let run = Guarded(0), gone = Guarded<Set<String>>([])
    private(set) var on = false
    private(set) var paused = false
    /// Goes up whenever what's downloaded, or on its way, changes.
    private(set) var version = 0

    /// What's still to come is kept, so closing Yield doesn't lose it.
    private func note() { let all = (queue + retry + active.keys.compactMap { k in now[k] }).unique(\.key); Store.save(Downloads.WAITING) { all.json } }
    private static let WAITING = "downloads-waiting.json"
    /// The ones that are being fetched right now.
    @ObservationIgnored private var now: [String: Track] = [:]
    /// After a start: what was still to come the last time, and what a phone's backup only brought the names of. Both are only offered.
    func wake() {
        let left = Track.list(Store.load(Downloads.WAITING)).filter { can($0) && !Offline.has($0.key) }, lost = Offline.lost.filter(can)
        Offline.lost = []
        if on { return }
        if !lost.isEmpty { app.offer(tf("{0} downloaded songs didn't come along to this phone. Download them again?", lost.count)) { [self] in add(lost, nil) } }
        else if !left.isEmpty { app.offer(tf("{0} downloads weren't finished. Go on?", left.count)) { [self] in add(left, nil) } }
    }

    private func can(_ s: Track) -> Bool { s.localPath == nil && !s.title.isBlank }
    func coming(_ key: String) -> Bool { _ = version; return pending.contains(key) }
    func has(_ key: String) -> Bool { _ = version; return Offline.has(key) }

    func state(_ songs: [Track]) -> Got {
        _ = version
        var any = false, all = true
        for s in songs where can(s) { if pending.contains(s.key) { return paused ? .paused : .busy }; any = true; all = all && Offline.has(s.key) }
        return any && all ? .all : .none
    }
    /// How much of these is in (0...1).
    func part(_ songs: [Track]) -> Double { _ = version; let c = songs.filter(can); return c.isEmpty ? 0 : c.reduce(0) { $0 + (Offline.has($1.key) ? 1 : active[$1.key] ?? 0) } / Double(c.count) }

    /// Downloads songs to keep, skipping the ones that are. `from` is the list they're from.
    func add(_ songs: [Track], _ from: String?) {
        let want = songs.filter { can($0) && !Offline.has($0.key) && !pending.contains($0.key) }.unique(\.key)
        if want.isEmpty {
            let coming = songs.contains { pending.contains($0.key) }
            if coming, paused { return resume() }
            return app.done(t(coming ? "Already downloading" : songs.contains(where: can) ? "Already downloaded" : "Nothing here to download"))
        }
        if !on {
            on = true; paused = false; total = 0; finished = 0; failed = 0; inARow = 0; retry = []; why = nil; number = app.number()
            single = from == nil && want.count == 1
            name = single ? want[0].title : from
        } else if name != from || single { name = nil; single = false }
        total += want.count
        for s in want { pending.insert(s.key); queue.append(s) }
        gone.with { g in for s in want { g.remove(s.key) } }
        version += 1
        resume()
    }

    func resume() {
        if !on { return }
        if paused {
            paused = false
            inARow = 0
            failed -= retry.count
            for s in retry where pending.insert(s.key).inserted { queue.append(s) }
            retry = []
        }
        for _ in 0..<max(min(Downloads.AT_ONCE - workers, queue.count), 0) { workers += 1; next(run.value) }
        version += 1
        show()
        Behind.keepGoing(t("Downloading"))
        note()
    }
    func pause() {
        if !on || paused { return }
        let words = single ? t("Download paused") : tf("Download paused, {0} of {1} songs done", finished, total)
        hold()
        app.offer(words) { [self] in resume() }
    }
    private func hold() { paused = true; run.with { $0 += 1 }; workers = 0; app.drop(number); version += 1; Behind.done() }

    /// Calls off the downloads of these songs. The ones that are done stay.
    func cancel(_ songs: [Track]) {
        let keys = Set(songs.map(\.key))
        total -= pending.filter(keys.contains).count
        queue.removeAll { keys.contains($0.key) }
        failed -= retry.filter { keys.contains($0.key) }.count
        retry.removeAll { keys.contains($0.key) }
        gone.with { $0.formUnion(pending.filter(keys.contains)) }
        pending.subtract(keys)
        if !pending.isEmpty { name = nil } // what's left isn't the whole list
        version += 1
        app.drop(number)
        over()
        app.done(t("Download cancelled"))
    }

    private func next(_ r: Int) {
        if r != run.value { return }
        if queue.isEmpty { workers -= 1; return over() }
        let s = queue.removeFirst(), key = s.key, words = app.set.downloadLyrics, run = run, gone = gone
        active[key] = 0
        now[key] = s
        let stop = { r != run.value || gone.with { $0.contains(key) } }
        let said = Guarded(Date.distantPast)
        let part = { (p: Double) in
            guard said.with({ if Date().timeIntervalSince($0) < 0.2 { return false }; $0 = Date(); return true }) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { if loads.active[key] != nil { loads.active[key] = p }; loads.show() } }
        }
        app.work({
            // (A long list takes its time: whoever asks YouTube for hundreds of songs at once is turned away.)
            while !stop() { let w = Yt.pace(s); if w <= 0 { break }; try? await Task.sleep(for: .seconds(min(w, 0.5))) }
            do { try await Offline.download(s, stop: stop, part: part) } catch {
                if stop() || Net.offline { throw error }
                try? await Task.sleep(for: .seconds(3))
                try await Offline.download(s, stop: stop, part: part)
            }
            // A song that plays without the internet has its lyrics then too.
            if words { await LyricsFinder.fetchToKeep(s) }
        }) { [self] got in var e: Error?; if case .failure(let x) = got { e = x }; came(s, e, r) }
    }

    private func came(_ s: Track, _ e: Error?, _ r: Int) {
        active[s.key] = nil
        now[s.key] = nil
        if e == nil { pending.remove(s.key); finished += 1; inARow = 0 }
        else if !pending.contains(s.key) {} // cancelled
        else if r != run.value { queue.insert(s, at: 0); if !paused { resume() } } // paused: first in line when it goes on
        else if let e {
            Store.log("download: \(s.title): \(said(e))")
            pending.remove(s.key)
            failed += 1; inARow += 1; why = e
            retry.append(s)
            // Offline, refused or out of space: the rest would only fail the same way. It waits for you.
            if inARow >= Downloads.GIVE_UP_AFTER { hold(); return app.fail(tf("Download paused at {0} of {1} songs", finished, total), e) }
        }
        version += 1
        if r == run.value { next(r) }
        note()
        show()
    }

    private func over() {
        if workers > 0 || !queue.isEmpty || paused && !retry.isEmpty || !on { return }
        on = false; paused = false
        pending = []
        retry = []
        note()
        app.drop(number)
        version += 1
        Behind.done()
        if finished + failed == 0 { return } // everything was called off
        let what = name.map { "“\($0)”" }
        if failed == 0 { app.done(tf("Downloaded {0}", what ?? (finished == 1 ? t("1 song") : tf("{0} songs", finished)))) }
        else { app.fail(total == 1 ? tf("Couldn't download {0}", what ?? t("the song")) : tf("{0} of {1} songs couldn't be downloaded", failed, total), why) }
    }

    /// Keeps the notice up to date. Anything else that's said goes first, and it comes back after.
    func show() {
        if !on || paused || total == 0 { return }
        let at = min(finished + failed + 1, total), part = ((Double(finished + failed) + active.values.reduce(0, +)) / Double(max(total, 1))).clamped(0, 0.99)
        let words = name.map { single ? tf("Downloading “{0}”", $0) : tf("Downloading “{0}”: {1} of {2}", $0, at, total) } ?? tf("Downloading {0} of {1} songs", at, total)
        app.standing(number, words, part) { [self] in pause() }
        Behind.show(words, part)
    }

    func remove(_ songs: [Track]) {
        let had = songs.filter { Offline.has($0.key) }
        for s in had { Offline.remove(s.key); LyricsFinder.dropKept(s) }
        version += 1
        if had.count == 1 { app.done(tf("Removed the download of “{0}”", had[0].title)) } else if !had.isEmpty { app.done(tf("Removed {0} downloads", had.count)) }
    }

    /// A list came in anew, and another service has other numbers for its songs: what was downloaded of them still is.
    func follow(_ was: [Track], _ now: [Track]) { let used = Set(app.everySong.map(\.key)); if Offline.follow(was, now, used: { used.contains($0) }) { version += 1 } }

    /// The lyrics of songs that were downloaded without them.
    func lyrics() {
        let want = Offline.songs().filter { $0.duration > 1 && !LyricsFinder.isKept($0) }
        if want.isEmpty || app.cutOff { return }
        let n = app.working(tf("Downloading lyrics: {0} of {1}", 1, want.count))
        app.work({ () -> Int in
            var here = 0
            for (i, s) in want.enumerated() {
                if Net.gone { break }
                await MainActor.run { app.progress(n, tf("Downloading lyrics: {0} of {1}", i + 1, want.count), Double(i) / Double(want.count)) }
                if await LyricsFinder.fetchToKeep(s) { here += 1 }
            }
            return here
        }) { r in app.drop(n); app.done(tf("Lyrics downloaded for {0} of {1} songs", (try? r.get()) ?? 0, want.count)) }
    }

    /// The menu's part about downloads, for songs of which some may be downloaded or on their way.
    func items(_ songs: [Track], _ from: String?) -> [Entry] {
        _ = version
        let coming = songs.filter { pending.contains($0.key) }, kept = songs.filter { Offline.has($0.key) }
        var out: [Entry] = []
        if !coming.isEmpty {
            out.append(paused ? .act("arrow.down.circle", t("Resume download")) { [self] in resume() } : .act("pause.circle", t("Pause download")) { [self] in pause() })
            out.append(.act("xmark.circle", t("Cancel download")) { [self] in cancel(coming) })
        } else if songs.filter(can).count > kept.count { out.append(.act("arrow.down.circle", t("Download")) { [self] in add(songs, from) }) }
        if kept.count == 1, songs.count == 1 { out.append(.act("arrow.down.circle.dotted", t("Remove download")) { [self] in remove(kept) }) }
        else if !kept.isEmpty { out.append(.sure("arrow.down.circle.dotted", kept.count == 1 ? t("Remove 1 download") : tf("Remove {0} downloads", kept.count), asks: t("Remove these downloads?")) { [self] in remove(kept) }) }
        return out
    }
}

/// Keeps Yield going when it isn't on the screen, for as long as something is being downloaded: the phone shows how far it is, and it can be
/// stopped there. Where the phone doesn't let it, there's half a minute, as every app has.
@MainActor enum Behind {
    private static var task: BGContinuedProcessingTask?
    private static var short = UIBackgroundTaskIdentifier.invalid
    private static var registered = false, asked = false, title = ""
    // (Whoever puts Yield on a phone from a computer adds something of theirs to its name.)
    private static let id = "\(Bundle.main.bundleIdentifier ?? "com.yesd3v.yield").downloads"

    static func keepGoing(_ what: String) {
        title = what
        if short == .invalid { short = UIApplication.shared.beginBackgroundTask { MainActor.assumeIsolated { end() } } }
        if asked || task != nil { return }
        if !registered {
            registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { t in
                guard let t = t as? BGContinuedProcessingTask else { return t.setTaskCompleted(success: false) }
                MainActor.assumeIsolated {
                    if !loads.on || loads.paused { return t.setTaskCompleted(success: true) }
                    task = t
                    t.progress.totalUnitCount = 1000
                    t.expirationHandler = { DispatchQueue.main.async { MainActor.assumeIsolated { task = nil; asked = false; loads.pause() } } }
                }
            }
        }
        guard registered else { return }
        let r = BGContinuedProcessingTaskRequest(identifier: id, title: "Yield", subtitle: what)
        r.strategy = .fail
        do { try BGTaskScheduler.shared.submit(r); asked = true } catch { Store.log("downloads: not without the screen: \(error.localizedDescription)") }
    }
    static func show(_ words: String, _ part: Double) {
        guard let t = task else { return }
        t.progress.completedUnitCount = Int64(part * 1000)
        t.updateTitle("Yield", subtitle: words)
    }
    static func done() {
        task?.setTaskCompleted(success: true)
        task = nil
        asked = false
        end()
    }
    private static func end() { if short != .invalid { UIApplication.shared.endBackgroundTask(short); short = .invalid } }
}
