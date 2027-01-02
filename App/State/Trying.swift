// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

/// Is this part of the drawing left out? Only while it's looked for what's heavy ("cut:blur,glass"), and never in a released version.
#if DEBUG
@MainActor @Observable private final class Cuts { var all: Set<String> = [] }
@MainActor private let cuts = Cuts()
@MainActor func without(_ what: String) -> Bool { cuts.all.contains(what) }
#else
@inline(__always) func without(_ what: String) -> Bool { false }
#endif

/// For trying things out, in versions that aren't released: goes straight to a page or changes a setting, asked when it's started from a
/// computer (`-try "tab:library;wait:2;player:1"`). "page:appearance", "set:Look=halftone", "import:https://…", "query:…", several with ";".
@MainActor enum Trying {
    static func start() {
        #if DEBUG
        setvbuf(stdout, nil, _IOLBF, 0)
        Store.speak = { print("yield: \($0)") }
        guard let all = UserDefaults.standard.string(forKey: "try") else { return }
        if all.contains("beat:") { Beat.shared.start() }
        Task {
            while !app.ready { try? await Task.sleep(for: .milliseconds(50)) }
            for one in all.cut(";") where !one.isBlank { await go(one.trimmed.before(":"), one.contains(":") ? one.trimmed.after(":") : "") }
            print("yield: tried")
        }
        #endif
    }

    #if DEBUG
    private static func go(_ what: String, _ v: String) async {
        switch what {
        case "wait": try? await Task.sleep(for: .seconds(Double(v) ?? 1))
        // The computer takes a picture when it reads this, and says so with a file.
        case "shot":
            let took = FileManager.default.temporaryDirectory.appendingPathComponent("took")
            try? FileManager.default.removeItem(at: took)
            print("yield: \(what) \(v)")
            for _ in 0..<2400 { if FileManager.default.fileExists(atPath: took.path) { break }; try? await Task.sleep(for: .milliseconds(50)) }
        // How evenly it was drawn since the last time this was asked, and what it took. ("sample" has the computer write down what it's busy with,
        // for so many seconds: "sample:pages 8".)
        case "beat": Beat.shared.tell(v)
        case "sample": print("yield: sample \(v)")
        case "cut": cuts.all = Set(v.cut(","))
        case "page": app.go(.setting(v), name: v)
        case "shelf": app.go(.shelf(v, here: false))
        // An artist's page from a file next to the library ("pages/jay-z.json"): the computers this runs on don't get any from YouTube.
        case "kept":
            guard let d = try? Data(contentsOf: Store.data.appendingPathComponent("pages/\(v).json")), let j = try? Json.parse(d) else { return print("yield: no page \(v)") }
            let songs = j["songs"].list.map { s in Track(title: s["Title"].str ?? "", artist: s["Artist"].str ?? "", album: s["Album"].str ?? "", explicit: s["IsExplicit"].bool, image: s["ImageUrl"].str, plays: s["Plays"].str ?? "") }
            let page = Page(title: j["title"].str ?? "", subtitle: j["subtitle"].str ?? "", image: j["image"].str, banner: j["banner"].str, songs: songs, songsTitle: "Top songs", allSongsId: "all", shelves: j["shelves"].list.map { Shelf($0) }, kept: Kept(id: v), isArtist: true, radio: RadioSeed(video: nil, list: "mix"))
            app.go(.namedArtist(page.title), image: page.image, name: page.title)
            app.top?.page = page
        // A curve in the equalizer ("eq:Rock"), or none ("eq:"); and the sheet that's open, all the way up.
        case "eq": let c = EqCurve.all.first { $0.name == v }; deck.change { $0.eqEnabled = c != nil; if let c { $0.eqGains = c.gains } }
        case "tall": if let s = Yield.front?.sheetPresentationController { s.animateChanges { s.selectedDetentIdentifier = .large } }
        // Moves what's scrolled on the screen to this place.
        case "scroll":
            func all(_ x: UIView) -> [UIScrollView] { ((x as? UIScrollView).map { [$0] } ?? []) + x.subviews.flatMap(all) }
            let top: UIView? = Yield.front?.view.window ?? Yield.front?.view, shown = top.map(all) ?? []
            if let s = shown.filter({ $0.window != nil && $0.bounds.width > 300 && $0.contentSize.height > $0.bounds.height && $0.convert($0.bounds, to: nil).minX == 0 }).max(by: { $0.contentSize.height < $1.contentSize.height }) { s.setContentOffset(CGPoint(x: 0, y: (Double(v) ?? 0) - s.adjustedContentInset.top), animated: false) }
        case "liked": app.go(.liked)
        case "down": app.go(.downloads)
        case "mine": if let p = app.playlists.first(where: { $0.name == v }) ?? app.playlists.first { app.go(.mine(p.id), image: p.cover, name: p.name) }
        case "mix": if let m = app.home.shelves.flatMap(\.items).first(where: { $0.kind == .mix && (v.isEmpty || $0.title == v) }) { app.open(m) }
        case "at": app.go(.at(v))
        case "artist": app.go(.namedArtist(v), name: v)
        case "tab": app.player = false; app.sheet = nil; for k in MainTab.allCases { app.stacks[k] = [] }; if let to = MainTab(rawValue: v), to != app.tab { app.pick(to) }
        case "player": app.playerShows = Int(v) ?? 0; app.player = true
        case "close": app.player = false; app.sheet = nil
        // The player on the whole screen: "full:", "full:wide" on its side, "full:off".
        case "full": app.player = v != "off"; try? await Task.sleep(for: .seconds(1)); app.full = v != "off"; if v == "wide" { try? await Task.sleep(for: .seconds(1)); Turn.to(.landscapeRight) }
        case "sheet":
            switch v {
            case "sound": app.sheet = .sound
            case "words": app.sheet = .words
            case "list": app.edit(nil)
            case "sections": app.sheet = .sections
            case "buttons": app.sheet = .buttons
            case "devices": app.sheet = .devices
            case "theme": app.sheet = .theme(ColorTheme.all[4])
            case "update": updates.pretend(); app.sheet = .update
            case "credits": if let s = deck.current { app.sheet = .credits(s) }
            case "wrong": if let s = deck.current { app.findOthers(s) }
            default: break
            }
        case "set": let k = v.before("="), x = v.after("="), j: Json = x == "true" ? .bool(true) : x == "false" ? .bool(false) : Double(x).map(Json.number) ?? .text(x); app.change { $0 = Settings($0.json.with(.object(.init([k], [j])))) }
        case "import": app.bringIn(v)
        case "query": app.pick(.search); app.search(v, now: true)
        // Somebody types "typing:a|ab|abc" and stops for 0.45 s after each; and what YouTube was asked for until now.
        case "typing": app.pick(.search); for w in v.cut("|") { app.search(w); try? await Task.sleep(for: .milliseconds(450)) }
        case "asked": print("yield: asked \(v) \(Questions.words); found \(app.foundSongs.count) songs, \(app.foundTiles.count) tiles, busy \(app.searchBusy), limited \(String(describing: app.searchLimited))")
        case "play": deck.toggle()
        case "list": deck.list(app.liked, Int(v) ?? 0)
        case "video": app.work({ var l: [Track] = []; for id in v.cut("+") { l.append(try await Yt.video(id)) }; return l }) { r in switch r { case .success(let l): deck.list(l, 0); case .failure(let e): print("yield: video: \(e)") } }
        // "ai:0,2": these songs of the open page count as made with AI, for pictures. Nothing of it is kept.
        case "ai": for n in v.cut(",").compactMap({ Int($0) }) { if let s = (app.top?.songs ?? app.everySong)[safe: n] { Ai.pretend(s) } }; Ai.found()
        // "dots:": the lyrics are being looked for, and it stays like that. "dots:30,60": nobody sings from 30 to 60 s.
        case "dots": let p = v.cut(",").compactMap { Double($0) }; if p.count == 2 { verses.pretendPause(p[0], p[1]) } else { verses.pretendWaiting() }
        case "seek": deck.seek(Double(v) ?? 0)
        // What comes next: "tapped:1" taps that liked song, "tapped:shuffle" presses the list's shuffle button, "tapped:hand" the player's.
        case "tapped":
            if v == "shuffle" { deck.all(app.liked, shuffled: true) } else if v == "hand" { deck.toggleShuffle() } else { deck.tapped(app.liked, Int(v) ?? 0) }
            let at = { (t: Track) in app.liked.firstIndex { $0.key == t.key } ?? -1 }
            print("yield: tapped \(v): plays \(deck.current.map(at) ?? -1), then \(deck.coming(5).map { at($0.song) }), shuffle \(deck.shuffle)")
        // An album leaves the Library: "gone:Graduation", and "gone:" does what the notice offers.
        case "gone":
            if let i = app.libraryAlbums.first(where: { $0.title == v }) { app.leaveLibrary(i) } else { app.notice?.click?() }
            print("yield: gone \(v): there \(app.libraryAlbums.contains { $0.title == v }), \(app.libraryAlbums.count) albums, hidden \(app.set.hidden), says \(app.notice?.text ?? "")")
        case "skip": deck.skip(byHand: true)
        // YouTube turns searches away, and what's said and plays then.
        case "nosearch": Questions.closed.value = true; _ = Questions.maySearch()
        case "told": print("yield: told \(v): “\(app.notice?.text ?? "nothing")”, plays \(deck.current?.title ?? "nothing") (\(deck.current.map { Yt.known($0) != nil ? "known" : "not looked up" } ?? "-")); \(Questions.tried.value) searches would have gone out, none for \(Int(Questions.rests)) s")
        case "repeat": for _ in 0..<3 where deck.repeats != .one { deck.cycleRepeat() }
        case "say": app.done(v)
        // Everything taken along: "near:48441,48442" for a program on the same computer, "carry:send", "carry:until=asked", "carry:yes" ...
        case "near": let p = v.cut(",").compactMap { UInt16($0) }; if p.count == 2 { carry.ports = (p[0], p[1]) }
        case "carry":
            switch v {
            case "send": carry.send()
            case "receive": carry.receive()
            case "pick": carry.pickFirst()
            case "yes": carry.answer(true)
            case "no": carry.answer(false)
            case "lost": carry.pretend(.failed(t("The other device went away")))
            default: if v.hasPrefix("until=") { for _ in 0..<600 { if carry.said.hasPrefix(v.after("=")) || carry.said.hasPrefix("failed") { break }; try? await Task.sleep(for: .milliseconds(50)) } }
            }
            print("yield: carry \(carry.said)")
        // Devices that sync: "nearsync:48601,48602" for a program on the same computer, "sync:x|drive|asked" pretends for pictures, "sync:look|pick|yes",
        // "sync:until=up 1", "sync:look=on", "sync:do=next", "sync:tell".
        case "nearsync": let p = v.cut(",").compactMap { UInt16($0) }; if p.count == 2 { sync.ports = (p[0], p[1]) }
        case "sync":
            let d = sync.devices.first?.called ?? ""
            switch v {
            case "x", "drive", "asked": sync.pretend(v)
            case "press": sync.press()
            // This phone controls the first device, and then: "sync:control;sync:far=toggle|next|queue|list|seek;sync:phone"
            case "control": sync.drive(d)
            case "phone": sync.drive(nil)
            case "look": sync.look()
            case "pick": sync.pickFirst()
            case "yes": sync.answer(true)
            case "look=on": sync.turn(d, \.look, true)
            case "bye": sync.letGo(d)
            case "add": sync.order(d, "add", obj(["songs": Array(app.liked.prefix(2)), "next": false]))
            case "like": if let s = app.liked.first { app.toggleLike(s) }
            default:
                if v.hasPrefix("far=") {
                    switch v.after("=") { case "toggle": stage.toggle(); case "next": stage.skip(); case "queue": stage.queue(Array(app.liked.prefix(2)), next: true); case "list": stage.list(app.playlists.first?.tracks ?? [], 2); default: stage.seek(61) }
                }
                if v.hasPrefix("do=") { sync.order(d, v.after("=")) }
                if v.hasPrefix("until=") { for _ in 0..<600 { if sync.told.contains(v.after("=")) { break }; try? await Task.sleep(for: .milliseconds(50)) } }
            }
            print("yield: sync \(sync.told)")
        // YouTube asked through a proxy: "proxy:http://me:secret@127.0.0.1:8899".
        case "proxy":
            app.change { $0.proxyMode = v.isEmpty ? "system" : "own"; $0.proxy = v }
            do { print("yield: proxy answered in \(try await Net.alive()) ms") } catch { print("yield: proxy: \((error as? Trouble)?.description ?? error.localizedDescription)") }
        // Plays a file of one's own, by a part of its name.
        case "own": if let s = app.locals.first(where: { $0.title.contains(v) }) { deck.list([s], 0) } else { print("yield: nothing called \(v) in \(app.locals.map(\.title))") }
        case "rescan": app.findLocals(); try? await Task.sleep(for: .seconds(1.5)); print("yield: own files \(app.locals.map { "\($0.title): \(Local.lossless($0) ?? "-")" }), lossless \(Local.losslessCount)")
        case "symbols": for n in v.cut(",") where UIImage(systemName: n) == nil { print("yield: no symbol \(n)") }
        case "work": _ = app.working(v)
        case "fail": app.fail(v)
        // Where the song is, how it's made and what's heard, a few times: it has to move on evenly.
        case "clock":
            for _ in 0..<(Int(v) ?? 4) {
                let s = Samples(2048), some = Engine.shared.look(s.p, 2048)
                let strong = (0..<2048).reduce(Float(0)) { $0 + s[$1] * s[$1] } / 2048
                print("yield: clock \(String(format: "%.3f", deck.position)) of \(String(format: "%.1f", deck.length)), playing \(deck.playing), busy \(deck.busy), heard \(some) \(String(format: "%.4f", strong.squareRoot())), line \(verses.lines.count), \(deck.current?.title ?? "-"); \(Engine.shared.about.replacingOccurrences(of: "\n", with: " | "))")
                try? await Task.sleep(for: .milliseconds(500))
            }
        case "home": print("yield: home: \(app.heard.count) listens, \(app.liked.count) liked, \(app.playlists.count) playlists, rows \(app.home.shelves.map { "\($0.title) \($0.items.count)" }), busy \(app.homeBusy), cut off \(app.cutOff)")
        default: print("yield: what's \(what)?")
        }
    }
    #endif
}

#if DEBUG
/// Counts the times the screen had to wait for the app.
@MainActor private final class Beat: NSObject {
    static let shared = Beat()
    private var last = 0.0, since = 0.0, frames = 0, late: [Double] = [], busy = (main: 0.0, all: 0.0)
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("beat.txt")

    func start() {
        try? Data().write(to: file)
        CADisplayLink(target: self, selector: #selector(tick)).add(to: .main, forMode: .common)
        again()
    }
    @objc private func tick(_ l: CADisplayLink) {
        let now = CACurrentMediaTime()
        if last > 0 { frames += 1; if now - last > l.duration * 1.7 { late.append(now - last - l.duration) } }
        last = now
    }
    private func again() { since = CACurrentMediaTime(); frames = 0; late = []; busy = Beat.used() }
    func tell(_ name: String) {
        let long = max(CACurrentMediaTime() - since, 0.001), u = Beat.used(), ms = { (v: Double) in String(Int((v * 1000).rounded())) }
        let line = "\(name): \(ms(long)) ms, \(frames) frames, late \(late.count) (\(late.sorted(by: >).prefix(6).map(ms).joined(separator: " "))), main \(ms((u.main - busy.main) / long)), all \(ms((u.all - busy.all) / long)) ms a second"
        if !name.isEmpty { print("yield: beat \(line)"); if let h = try? FileHandle(forWritingTo: file) { h.seekToEndOfFile(); h.write(Data((line + "\n").utf8)); try? h.close() } }
        again()
    }
    /// The seconds a processor worked for the thread everything on the screen comes from, and for all of them.
    private static func used() -> (main: Double, all: Double) {
        var i = thread_basic_info(), n = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
        let me = pthread_mach_thread_np(pthread_self())
        _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { thread_info(me, thread_flavor_t(THREAD_BASIC_INFO), $0, &n) } }
        let main = Double(i.user_time.seconds + i.system_time.seconds) + Double(i.user_time.microseconds + i.system_time.microseconds) / 1e6
        var r = rusage()
        getrusage(RUSAGE_SELF, &r)
        return (main, Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6)
    }
}
#endif
