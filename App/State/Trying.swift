// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

/// For trying things out, in versions that aren't released: goes straight to a page or changes a setting, asked when it's started from a
/// computer (`-try "tab:library;wait:2;player:1"`). "page:appearance", "set:Look=halftone", "import:https://…", "query:…", several with ";".
@MainActor enum Trying {
    static func start() {
        #if DEBUG
        setvbuf(stdout, nil, _IOLBF, 0)
        Store.speak = { print("yield: \($0)") }
        guard let all = UserDefaults.standard.string(forKey: "try") else { return }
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
        // ("film" starts a film, and "cut" ends it.)
        case "shot", "film", "cut":
            let took = FileManager.default.temporaryDirectory.appendingPathComponent("took")
            try? FileManager.default.removeItem(at: took)
            print("yield: \(what) \(v)")
            for _ in 0..<2400 { if FileManager.default.fileExists(atPath: took.path) { break }; try? await Task.sleep(for: .milliseconds(50)) }
        case "page": app.go(.setting(v), name: v)
        case "shelf": app.go(.shelf(v, here: false))
        case "liked": app.go(.liked)
        case "down": app.go(.downloads)
        case "mine": if let p = app.playlists.first(where: { $0.name == v }) ?? app.playlists.first { app.go(.mine(p.id), image: p.cover, name: p.name) }
        case "mix": if let m = app.home.shelves.flatMap(\.items).first(where: { $0.kind == .mix && (v.isEmpty || $0.title == v) }) { app.open(m) }
        case "at": app.go(.at(v))
        case "artist": app.go(.namedArtist(v), name: v)
        case "tab": app.player = false; app.sheet = nil; for k in MainTab.allCases { app.stacks[k] = [] }; if let to = MainTab(rawValue: v), to != app.tab { app.pick(to) }
        case "player": app.playerShows = Int(v) ?? 0; app.player = true
        case "close": app.player = false; app.sheet = nil
        case "sheet":
            switch v {
            case "sound": app.sheet = .sound
            case "words": app.sheet = .words
            case "list": app.edit(nil)
            case "sections": app.sheet = .sections
            case "theme": app.sheet = .theme(ColorTheme.all[4])
            case "update": updates.pretend(); app.sheet = .update
            case "credits": if let s = deck.current { app.sheet = .credits(s) }
            case "wrong": if let s = deck.current { app.findOthers(s) }
            default: break
            }
        case "set": let k = v.before("="), x = v.after("="), j: Json = x == "true" ? .bool(true) : x == "false" ? .bool(false) : Double(x).map(Json.number) ?? .text(x); app.change { $0 = Settings($0.json.with(.object(.init([k], [j])))) }
        case "import": app.bringIn(v)
        case "query": app.pick(.search); app.search(v, now: true)
        case "play": deck.toggle()
        case "list": deck.list(app.liked, Int(v) ?? 0)
        case "video": app.work({ var l: [Track] = []; for id in v.cut("+") { l.append(try await Yt.video(id)) }; return l }) { r in switch r { case .success(let l): deck.list(l, 0); case .failure(let e): print("yield: video: \(e)") } }
        case "seek": deck.seek(Double(v) ?? 0)
        case "skip": deck.skip(byHand: true)
        case "say": app.done(v)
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
