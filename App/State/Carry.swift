// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Observation
import UIKit

/// Taking everything along to another device, or getting it from one: over the Wi-Fi (`Nearby`), or as a file. What's in it is in `Pack`.
/// Where it arrives, nothing is taken away: what's new is added to what's there.
@MainActor let carry = Carry()
@MainActor @Observable final class Carry {
    enum Step {
        case rest
        /// This one sends: it looks, one is picked, both show the number, and off it goes.
        case looking([Nearby.Device])
        case picked(Nearby.Who)
        case met(Nearby.Who, String)
        case sending(Nearby.Who, Double)
        case sent(Nearby.Who)
        /// This one receives.
        case waiting
        case asked(Nearby.Who, String, [Pack.Count])
        case getting(Nearby.Who, Double)
        /// A file was opened.
        case opened(Pack.Opened)
        /// It's all here: what of it was new.
        case here([Pack.Count])
        case failed(String)

        /// Something is under way, so the screen stays on. (The Wi-Fi sleeps with it.)
        var isBusy: Bool { switch self { case .rest, .here, .failed, .opened, .sent: return false; default: return true } }
        fileprivate var who: Nearby.Who { switch self { case .picked(let w), .met(let w, _), .sending(let w, _), .asked(let w, _, _), .getting(let w, _): return w; default: return Nearby.Who() } }
    }
    private(set) var step = Step.rest { didSet { UIApplication.shared.isIdleTimerDisabled = step.isBusy } }
    /// Whether the settings and the look are wanted, too.
    var withSettings = true
    @ObservationIgnored private var talk: Nearby.Talk?
    @ObservationIgnored private var number = 0

    /// (The phone only tells an app its own name if Apple allowed it that: for most it's "iPhone".)
    static var me: Nearby.Who { Nearby.Who(name: Nearby.plain(UIDevice.current.name), system: "ios") }

    // MARK: - everything there is to take along

    private struct Mine: Sendable {
        let liked: [Track], playlists: [Playlist], imported: [String: [Track]], heard: [Listen], set: Settings, artists: [Followed], stats: Json, prefs: Json, not: Json, me: Nearby.Who, version: String
    }
    private func mine() -> Mine { Mine(liked: app.liked, playlists: app.playlists, imported: app.imported, heard: app.heard, set: app.set, artists: news.artists, stats: stats.json, prefs: deck.prefsJson, not: Not.json, me: Carry.me, version: Updates.mine) }

    nonisolated private static func pack(_ m: Mine) -> Json {
        var pictures: [(String, Json)] = [], room = Pack.PICTURES
        for p in (m.playlists.compactMap(\.coverPath) + [m.set.mixImage].compactMap { $0 }).unique({ $0 }) where !Covers.isDrawn(p) && !p.contains("|") {
            guard let d = try? Data(contentsOf: Local.file(p)), d.count <= Pack.PICTURE, d.count <= room else { continue }
            room -= d.count
            pictures.append((p, .text(Seal.text(d))))
        }
        let yt = Yt.all, s = m.set
        return obj(["format": Pack.FORMAT, "version": 1, "made": Store.now(), "from": obj(["name": m.me.name, "system": m.me.system, "yield": m.version]),
            "library": obj(["liked": m.liked, "playlists": m.playlists, "saved": s.collections, "tracks": m.imported, "pinned": s.pinned, "away": s.hidden, "order": [String](), "following": Json.array(m.artists.map(\.json))]),
            "listening": obj(["history": m.heard, "stats": m.stats, "not_interested": m.not]),
            "songs": obj(["own": m.prefs, "picked": yt.picked, "matches": yt.matches, "loudness": yt.loudness, "covers": Links.found]),
            "settings": Pack.settings(s.json), "phone": obj(["pinned": s.pinnedSongs, "recent": s.recentTiles]),
            "mix": s.mixOwn ? s.mixImage : nil, "pictures": Json.object(.init(pictures.map(\.0), pictures.map(\.1)))])
    }

    /// Everything as it is now, as a file next to the others: it can be opened like any other.
    func keepFile(_ name: String) { let m = mine(); app.work({ let j = Carry.pack(m); Store.save(name) { j } }) { _ in } }

    // MARK: - taking it over

    /// Everything as it was before something was added, to put it back.
    private struct Before { let at: String, set: Settings, library: Yield.Shelves, artists: [Followed], stats: Json, prefs: Json, not: Json }
    @ObservationIgnored private var before: Before?

    private func take(_ j: Json) {
        let settings = withSettings, m = mine(), was = Before(at: Store.now(), set: m.set, library: app.library, artists: m.artists, stats: m.stats, prefs: m.prefs, not: m.not)
        app.work({ () -> Pack.Brought in
            // (On the disk too: whatever goes wrong, it's not lost. It can be opened like any other.)
            let now = Carry.pack(m)
            Store.save("before-moving.json") { now }
            return Pack.Brought(j)
        }) { [self] r in
            guard let b = try? r.get() else { step = .failed(t("What came couldn't be read")); return }
            before = was
            let l = app.library
            let liked = Pack.added(l.liked, b.liked)
            var lists = 0
            let playlists = l.playlists.map { p -> Playlist in
                guard let x = b.playlists.first(where: { $0.id == p.id }) else { return p }
                var n = p
                n.tracks = Pack.added(p.tracks, x.tracks)
                if n.tracks.count > p.tracks.count { lists += 1 }
                return n
            } + b.playlists.filter { x in if l.playlists.contains(where: { $0.id == x.id }) { return false }; lists += 1; return true }
            let saved = b.saved.filter { !app.isKept($0.id) }, follow = b.following.filter { a in !news.artists.contains { $0.id == a.id } }
            let had = Set(l.heard.map { $0.key + $0.at }), plays = b.heard.unique { $0.key + $0.at }.filter { !had.contains($0.key + $0.at) }
            app.library = Yield.Shelves(liked: liked, playlists: playlists, imported: l.imported.merging(b.tracks) { $1.count > $0.count ? $1 : $0 }, heard: Array((l.heard + plays).sorted { $0.at > $1.at }.prefix(2000)))
            news.bring(follow)
            Not.bring(j["listening"]["not_interested"])
            stats.bring(j["listening"]["stats"])
            deck.bring(prefs: j["songs"]["own"])
            Yt.learn(j["songs"]["matches"], j["songs"]["picked"], j["songs"]["loudness"])
            Links.learn(j["songs"]["covers"])
            app.change {
                $0.collections += saved
                $0.pinned = ($0.pinned + j["library"]["pinned"].strings).unique { $0 }
                $0.hidden = ($0.hidden + j["library"]["away"].strings).unique { $0 }
                $0.pinnedSongs = Pack.added($0.pinnedSongs, Pack.songs(j["phone"]["pinned"]))
                if settings { $0 = Pack.taken($0, j["settings"]); if let mix = b.mix { $0.mixOwn = true; $0.mixImage = mix } }
            }
            let changed = settings && Pack.settings(app.set.json).written != Pack.settings(was.set.json).written
            let new = obj(["liked": liked.count - l.liked.count, "playlists": lists, "saved": saved.count, "following": follow.filter(\.chosen).count, "history": plays.count, "settings": changed ? 1 : 0])
            app.libraryIsNew()
            step = .here(Pack.counts(new))
            app.done(t("Everything is here"))
        }
    }

    private func putBack() {
        guard let b = before else { return }
        before = nil
        // (What was played since then stays.)
        var l = b.library
        l.heard = app.heard.filter { $0.at > b.at } + l.heard
        app.library = l
        news.put(b.artists)
        Not.put(b.not)
        stats.put(b.stats)
        deck.put(prefs: b.prefs)
        app.change { $0 = b.set }
        app.libraryIsNew()
        step = .rest
        app.done(t("Everything is back how it was"))
    }

    // MARK: - over the Wi-Fi

    private func begin(_ s: Step) -> Int { stop(); step = s; return number }
    /// Whoever looks or waits stops that.
    func stop() { ended(); number += 1; step = .rest }
    private func ended() { talk?.stop(); talk = nil }

    /// Only for trying it out with a program on the same computer: my port, and the other one's.
    @ObservationIgnored var ports: (UInt16, UInt16)?
    private func around() -> Nearby.Around? {
        let a = ports.map { Nearby.Around.here($0.0, $0.1) } ?? Nearby.Around.real()
        if !a.isSomewhere { step = .failed(t("This phone isn't in a Wi-Fi right now")) }
        return a.isSomewhere ? a : nil
    }
    func send() {
        let n = begin(.looking([])), m = mine()
        guard let a = around() else { return }
        app.work({ () -> (Data, Json) in let j = Carry.pack(m); return (j.data, Pack.about(j)) }) { [self] r in
            guard n == number, let (d, about) = try? r.get() else { return }
            talk = Nearby.send(a, m.me, about, d) { e in DispatchQueue.main.async { MainActor.assumeIsolated { carry.said(n, e) } } }
        }
    }
    func receive() {
        let n = begin(.waiting)
        guard let a = around() else { return }
        talk = Nearby.receive(a, Carry.me) { e in DispatchQueue.main.async { MainActor.assumeIsolated { carry.said(n, e) } } }
    }
    func pick(_ d: Nearby.Device) { talk?.pick(d); step = .picked(d.who) }

    /// Yes or no to what's asked: whether it may come, whether a file is taken over, and whether that stays.
    func answer(_ yes: Bool) {
        switch step {
        case .asked(let who, _, _): talk?.answer(yes); step = yes ? .getting(who, 0) : .waiting
        case .opened(let o): if yes { take(o.pack) } else { step = .rest }
        case .here: if yes { before = nil; step = .rest } else { putBack() }
        default: step = .rest
        }
    }

    private func said(_ n: Int, _ e: Nearby.Event) {
        if n != number { return }
        let who = step.who
        switch e {
        case .found(let all): if case .looking = step { step = .looking(all) }
        case .met(let w, let number, let about): if case .picked = step { step = .met(w, number) } else { step = .asked(w, number, Pack.counts(about)) }
        case .allowed: step = .sending(who, 0)
        case .part(let p): if case .getting = step { step = .getting(who, p) } else { step = .sending(who, p) }
        case .sent: ended(); step = .sent(who); app.done(tf("Everything is on {0} now", who.name))
        case .got(let d):
            ended()
            app.work({ try Json.parse(d) }) { [self] r in if let j = try? r.get(), j["format"].str == Pack.FORMAT { take(j) } else { step = .failed(t("What came couldn't be read")) } }
        case .failed(let why):
            ended()
            switch why {
            case .no: step = .failed(tf("{0} said no", who.name))
            case .gone: step = .failed(who.name.isEmpty ? t("The other device went away") : tf("{0} went away or can't be reached", who.name))
            case .other: step = .failed(t("The two didn't understand each other. Is Yield up to date on both?"))
            case .network: step = .failed(t("Yield can't use your network"))
            }
        }
    }

    /// Off that page nobody could say yes: it isn't waited or looked for any more. (What's under way goes on.)
    func left() { switch step { case .looking, .waiting, .picked, .met, .asked: stop(); default: break } }

    // MARK: - as a file

    /// Makes the file, and hands it on once it's there.
    func save(_ then: @escaping @MainActor (Data) -> Void) { let m = mine(); app.work({ Carry.pack(m).data }) { r in if let d = try? r.get() { then(d) } } }

    func open(_ u: URL) {
        app.work({ () -> Pack.Opened in
            let mine = u.startAccessingSecurityScopedResource()
            defer { if mine { u.stopAccessingSecurityScopedResource() } }
            if let n = try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize, n > Nearby.MOST { throw other("too big") }
            guard let o = Pack.open(try Json.parse(Data(contentsOf: u))) else { throw other("something else") }
            return o
        }) { [self] r in if let o = try? r.get() { step = .opened(o) } else { step = .failed(t("That file isn't Yield's data")) } }
    }

    #if DEBUG
    /// Where it stands, in a word and a few numbers (for Trying).
    var said: String {
        func n(_ all: [Pack.Count]) -> String { all.map { "\($0.name) \($0.n)" }.joined(separator: ", ") }
        switch step {
        case .rest: return "rest"
        case .looking(let all): return all.isEmpty ? "looking" : "found \(all.map(\.who.name))"
        case .picked: return "picked"
        case .met(_, let x): return "met \(x)"
        case .sending: return "sending"
        case .sent(let w): return "sent to \(w.name)"
        case .waiting: return "waiting"
        case .asked(let w, let x, let all): return "asked by \(w.name) \(x): \(n(all))"
        case .getting: return "getting"
        case .opened(let o): return "opened \(n(o.what))"
        case .here(let all): return "here: \(n(all))"
        case .failed(let why): return "failed: \(why)"
        }
    }
    func pretend(_ s: Step) { step = s }
    func pickFirst() { if case .looking(let all) = step, let d = all.first { pick(d) } }
    #endif
}
