// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

@testable import Core
import Foundation
import Testing

/// Everything taken along to another device: sealed, found, and taken over.
@Suite(.serialized) struct Carried {
    // MARK: sealed

    @Test func twoAgreeAndNobodyElseDoes() throws {
        let a = Seal.Key(), b = Seal.Key(), na = Seal.random(16), nb = Seal.random(16)
        let x = try Seal.agree(a, b.open, first: (a.open, na), second: (b.open, nb)), y = try Seal.agree(b, a.open, first: (a.open, na), second: (b.open, nb))
        #expect(x.number == y.number && Pattern("^\\d{3} \\d{3}$").isIn(x.number))
        let said = Data("everything".utf8), sealed = try x.first.close(said)
        #expect(try y.first.open(sealed) == said)
        // The same again isn't the next one, and what was changed isn't anything.
        #expect(throws: (any Error).self) { try y.first.open(sealed) }
        var more = try x.second.close(said)
        more[3] = more[3] &+ 1
        #expect(throws: (any Error).self) { try y.second.open(more) }
        // A point beside the curve is no key.
        var bad = b.open
        bad[64] = bad[64] &+ 1
        #expect(throws: (any Error).self) { try Seal.Key().with(bad) }
        #expect(Seal.bytes(Seal.text(na)) == na && Seal.bytes(Seal.text(Data([250, 255]))) == Data([250, 255]) && Seal.text(Data([250, 255])) == "-v8")
    }
    @Test func derivedAsTheStandardSays() {
        // RFC 5869, its first example: the first block of what comes out, with a one-letter difference in what it's for.
        let salt = Data(0...12), secret = Data(repeating: 11, count: 22)
        #expect(Seal.derive(salt, secret, "pqrst").count == 32 && Seal.derive(salt, secret, "pqrst") != Seal.derive(salt, secret, "pqrsu"))
        #expect(Seal.sha256(Data("a".utf8), Data("bc".utf8)).map { String(format: "%02x", $0) }.joined() == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    // MARK: finding each other

    private final class Heard: @unchecked Sendable {
        private let all = Guarded<[Nearby.Event]>([])
        func tell(_ e: Nearby.Event) { all.with { $0.append(e) } }
        func next<T>(_ seconds: Double = 12, _ want: (Nearby.Event) -> T?) async throws -> T {
            let until = Date().addingTimeInterval(seconds)
            while Date() < until {
                if let e = all.with({ $0.isEmpty ? nil : $0.removeFirst() }) { if let t = want(e) { return t } } else { try await Task.sleep(nanoseconds: 10_000_000) }
            }
            throw other("nothing happened")
        }
        var isQuiet: Bool { all.value.isEmpty }
    }
    private func found(_ e: Nearby.Event) -> Nearby.Device? { if case .found(let all) = e { return all.first }; return nil }
    private func met(_ e: Nearby.Event) -> (Nearby.Who, String, Json)? { if case .met(let w, let n, let a) = e { return (w, n, a) }; return nil }

    @Test func oneWaitsAndTheOtherFindsIt() async throws {
        let pack = Data((0..<300_000).map { UInt8($0 * 7 % 251) }), a = Heard(), b = Heard()
        let r = Nearby.receive(.here(48421, 48422), .init(name: "the phone", system: "ios")) { a.tell($0) }
        let s = Nearby.send(.here(48422, 48421), .init(name: "the\u{202E} other\n", system: "ios"), obj(["liked": 3]), pack) { b.tell($0) }
        let d = try await b.next { found($0) }
        #expect(d.who == .init(name: "the phone", system: "ios"))
        s.pick(d)
        let asked = try await a.next { met($0) }
        #expect(asked.0.name == "the other" && asked.2["liked"].int == 3)
        #expect(try await b.next { met($0) }.1 == asked.1, "both show the same number")
        r.answer(true)
        #expect(try await a.next { e -> Data? in if case .got(let d) = e { return d }; return nil } == pack)
        _ = try await b.next { e -> Bool? in if case .sent = e { return true }; return nil }
    }
    @Test func noMeansNo() async throws {
        let a = Heard(), b = Heard()
        let r = Nearby.receive(.here(48423, 48424), .init(name: "the phone", system: "ios")) { a.tell($0) }
        let s = Nearby.send(.here(48424, 48423), .init(name: "the other", system: "ios"), obj([:]), Data()) { b.tell($0) }
        s.pick(try await b.next { found($0) })
        _ = try await a.next { met($0) }
        r.answer(false)
        #expect(try await b.next { e -> Nearby.Why? in if case .failed(let w) = e { return w }; return nil } == .no)
        try await Task.sleep(nanoseconds: 500_000_000)
        #expect(a.isQuiet, "it goes on waiting")
        r.stop()
    }
    /// The page was open a moment ago, and opens again before the one before it has let go of its door.
    @Test func whoLooksAgainAtOnceIsFoundAllTheSame() async throws {
        let b = Heard(), me = Nearby.Who(name: "the phone", system: "ios")
        let before = (0..<3).map { _ in Nearby.receive(.here(48427, 48428).attached("one"), me) { _ in } }
        try await Task.sleep(nanoseconds: 300_000_000)
        let r = Nearby.receive(.here(48427, 48428).attached("one"), me) { _ in }
        try await Task.sleep(nanoseconds: 200_000_000)
        before.forEach { $0.stop() }
        let s = Nearby.send(.here(48428, 48427).attached("two"), .init(name: "the other", system: "ios"), obj([:]), Data()) { b.tell($0) }
        #expect(try await b.next { found($0) }.who == me)
        r.stop(); s.stop()
    }
    @Test func everybodyInTheNetworkIsAsked() {
        func ip(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) -> UInt32 { a << 24 | b << 16 | c << 8 | d }
        let home = Nearby.neighbours(ip(192, 168, 1, 23), ip(255, 255, 255, 0))
        #expect(home.count == 253 && home.first == ip(192, 168, 1, 1) && home.last == ip(192, 168, 1, 254) && !home.contains(ip(192, 168, 1, 23)))
        #expect(Nearby.neighbours(ip(172, 20, 10, 1), ip(255, 255, 255, 240)) == (2...14).map { ip(172, 20, 10, $0) }, "a phone's own hotspot")
        #expect(Nearby.neighbours(ip(10, 1, 7, 9), ip(255, 0, 0, 0)).count == 253, "of a very large network the nearest")
        #expect(Nearby.neighbours(ip(10, 1, 7, 9), ip(255, 255, 255, 255)).isEmpty)
    }

    // MARK: what's taken over

    @Test func onlyWhatMakesSenseIsTaken() throws {
        var s = Settings()
        s.proxy = "http://mine"; s.cacheLimitMb = 77; s.recentSearches = ["mbdtf"]; s.themeId = "mint"
        let n = Pack.taken(s, try Json.parse(#"""
        {"Look":"halftone","BackdropTint":900,"Language":7,"Proxy":"http://theirs","CacheLimitMb":1,"MixDots":"no","ThemeId":"nobodys","EqEnabled":true,
        "EqGains":[0,2,4,6,8,10,8,6,4,2],"RecentSearches":["kanye","mbdtf"],"OwnThemes":[{"Id":"7","Name":"Dusk","Main":"#112233","Second":"#445566","IsOwn":true},7],"Taste":{"Fresh":61.0},"MiniWidth":300}
        """#))
        #expect(n.look == "halftone" && n.backdropTint == 100 && n.language == "windows" && n.proxy == "http://mine" && n.cacheLimitMb == 77 && n.mixDots && n.themeId == "mint")
        #expect(n.sound.eqEnabled && n.sound.eqGains.count == 5 && n.recentSearches == ["mbdtf", "kanye"] && n.ownThemes.map(\.name) == ["Dusk"] && n.taste.fresh == 61 && n.taste.depth == 50)
        #expect(n.json["MiniWidth"].isNull)
        #expect(Pack.taken(s, try Json.parse(##"{"ThemeId":"7","OwnThemes":[{"Id":"7","Name":"Dusk","Main":"#112233","Second":"#445566"}]}"##)).themeId == "7")
        #expect(Pack.taken(n, n.json) == n)
        // Every setting goes along, belongs to the phone, or goes another way.
        let stays = ["Welcomed", "OfflineMode", "CacheLimitMb", "ShowLocal", "UpdatesAuto", "SkippedUpdate", "ProxyMode", "Proxy", "ProxyOnlyYoutube"]
        let otherwise = ["SavedCollections", "PinnedLibrary", "PinnedSongs", "HiddenAlbums", "RecentTiles", "MixOwn", "MixImage"]
        for (k, _) in Settings().json.map { #expect([Pack.TAKEN, Pack.GROWING, stays, otherwise].filter { $0.contains(k) }.count == 1, "\(k)") }
    }
    @Test func tenBandsAsFive() {
        #expect(five(Array(repeating: 3, count: 10)) == [3, 3, 3, 3, 3] && five([20, 20, 0, 0, 0, 0, 0, 0, 0, 0]) == [12, 0, 0, 0, 0] && five([1, 2, 3, 4, 5]) == [1, 2, 3, 4, 5] && five([1]) == [0, 0, 0, 0, 0])
    }
    @Test func nothingLeadsToSomebodysServer() throws {
        let all = Pack.songs(try Json.parse(#"[{"Title":"a","LocalPath":"//evil/share/a.mp3","ImageUrl":"\\\\evil\\a.png"},{"Title":"b","ImageUrl":"https://i.scdn.co/b"},{"Title":""},{"SpotifyId":"gone"},{"Title":"c","LocalPath":"own/../../x.mp3"}]"#))
        #expect(all.map(\.title) == ["a", "b", "", "c"] && all.map(\.image) == [nil, "https://i.scdn.co/b", nil, nil] && all.allSatisfy { $0.localPath == nil })
        #expect(Pack.keep(picture: Seal.text(Data("MZ no picture".utf8))) == nil)
        #expect(Pack.keep(picture: Seal.text(Data([0x89, 0x50, 0x4E, 0x47, 1])))?.hasSuffix(".png") == true)
        #expect(Pack.open(try Json.parse(#"{"format":"something"}"#)) == nil)
    }
    @Test func aPackageIsRead() throws {
        let j = try Json.parse(#"""
        {"format":"yield-data","version":1,"made":"2026-12-31T20:00:00Z","from":{"name":"PC","system":"windows"},
        "library":{"liked":[{"Title":"Flashing Lights","Artist":"Kanye West","SpotifyId":"s1"}],"playlists":[{"Id":"p","Name":"Mine","Tracks":[{"Title":"x"}],"CoverPath":"C:\\a.png"},{"Name":"no id"}],"saved":[],"tracks":{"k":[{"Title":"y"}]},"following":[{"Id":"UC1","Name":"Ye"}]},
        "listening":{"history":[{"Key":"sp:s1","Title":"Flashing Lights","AtUtc":"2026-12-30T10:00:00Z"},{"Key":"odd"}]},"settings":{"Look":"glass"},"pictures":{"C:\\a.png":"iVBORwE"}}
        """#)
        let o = try #require(Pack.open(j)), b = Pack.Brought(j)
        #expect(o.who == .init(name: "PC", system: "windows") && o.made == "2026-12-31" && o.what.map(\.n) == [1, 2, 1, 2, 1])
        #expect(b.liked.map(\.key) == ["sp:s1"] && b.playlists.map(\.name) == ["Mine"] && b.playlists[0].coverPath?.hasPrefix("data/pictures/") == true && b.tracks["k"]?.count == 1 && b.following.count == 1 && b.heard.count == 1)
        #expect(Pack.added(b.liked, b.liked + [Track(title: "new")]).map(\.title) == ["Flashing Lights", "new"])
    }
}

/// What the big audit of 31 December 2026 found.
@Suite(.serialized) struct Audited {
    @Test func brokenLinksDoNoHarm() {
        #expect(Net.unescape("%") == "%" && Net.unescape("a%2") == "a%2" && Net.unescape("a%20b") == "a b")
        for l in ["https://music.youtube.com/watch?v=%", "https://music.apple.com/us/album/x/123?i=%zz", "https://music.amazon.com/albums/B0ABCDEFGH?trackAsin=%", "spotify:track:%", "https://"] { _ = Links.parse(l) }
    }
    @Test func aLineSungTwiceIsThereTwice() {
        let l = LyricsFinder.parseLrc("[00:01.00][00:21.00]Hum it back to me\n[00:11.00]Row until the morning\n").filter { !$0.isBreak }
        #expect(l.map(\.time) == [1, 11, 21] && l.map(\.text) == ["Hum it back to me", "Row until the morning", "Hum it back to me"])
    }
    @Test func surroundKeepsItsMiddle() {
        func of(_ n: Int, _ o: Surround.Order, _ at: Int) -> (Float, Float) {
            var s = [Float](repeating: 0, count: n), d: [Float] = [0, 0]
            s[at] = 1
            Surround.put(&s, 1, Surround.weights(n, o), &d)
            return (d[0], d[1])
        }
        for (o, middle, left, bass) in [(Surround.Order.left, 2, 0, 3), (.middle, 0, 1, 5), (.between, 1, 0, 5)] {
            let m = of(6, o, middle), l = of(6, o, left), b = of(6, o, bass)
            #expect(m.0 == m.1 && m.0 > 0.3 && l.0 > 0.5 && l.1 == 0 && b.0 == 0 && b.1 == 0, "\(o)")
        }
        for o in [Surround.Order.left, .middle, .between] { for n in 1...8 { #expect(Surround.weights(n, o).count == n) } }
        #expect(of(1, .left, 0) == (1, 1) && of(2, .middle, 1) == (0, 1))
    }
    @Test func nothingIsMissingAtTheEnd() {
        for speed in [0.85, 1.25] {
            let rate = 48000, s = Stretch(rate), line = FrameLine(), out = Samples(4096), d = line.grow(rate * 4)
            for i in 0..<(rate * 2) { let v = Float(sin(Double(i) * 0.05)); d[i * 2] = v; d[i * 2 + 1] = v }
            line.grown(rate * 4)
            var n = 0
            while true { let k = s.read(out.p, 4096, speed, 1, line, over: true); n += k; if k < 4096 { break } }
            let long = Double(n / 2) / Double(rate)
            #expect(abs(long - 2 / speed) < 0.02, "\(speed): \(long)")
        }
    }
    @Test func namesStayWhole() {
        #expect(people(Track(title: "x", artist: "Tyler, The Creator, Kali Uchis", spotifyId: "s")) == ["Tyler, The Creator", "Kali Uchis"])
        #expect(people(Track(title: "x", artist: "Mumford & Sons, Somebody & Friends", spotifyId: "s")) == ["Mumford & Sons", "Somebody & Friends"], "an & on Spotify is part of a name")
        #expect(people(Track(title: "x", artist: "JAY-Z & Alicia Keys")) == ["JAY-Z", "Alicia Keys"])
    }
    @Test func proxiesAreReadTheWaysPeopleWriteThem() {
        #expect(Way.parse("127.0.0.1:8080") == Way(host: "127.0.0.1", port: 8080) && Way.parse(" socks5://127.0.0.1:1080/ ") == Way(socks: true, host: "127.0.0.1", port: 1080))
        #expect(Way.parse("http://me:se%3Acr%40t@example.com:3128") == Way(host: "example.com", port: 3128, user: "me", pass: "se:cr@t"))
        #expect(Way.parse("example.com:3128:me:secret") == Way(host: "example.com", port: 3128, user: "me", pass: "secret"))
        for no in ["", "example.com", "http://example.com", "ftp://example.com:21", "example.com:0", "example.com:99999", "a b:80", "://:1", "example.com:80:me"] { #expect(Way.parse(no) == nil, "\(no)") }
        #expect("\(Way.parse("http://me:secret@example.com:3128")!)" == "example.com:3128", "no password in what's shown or logged")
        #expect(Way.isYoutube("rr3---sn-4g5e6nzz.googlevideo.com") && !Way.isYoutube("notyoutube.com") && !Way.isYoutube("lrclib.net"))
    }
    @Test func whySomethingIsMissing() {
        #expect(Trouble.refused.limited && Trouble.status(429).limited && Trouble.status(403).limited && !Trouble.status(500).limited && !Trouble.down("x").limited)
    }
    @Test func losslessFilesTakeTheRightPlace() {
        let mine = Track(title: "Flashing Lights (feat. Dwele)", artist: "Kanye West", album: "Graduation", duration: 237.5, localPath: "own/1.flac")
        func it(_ title: String, _ by: String, _ long: Double) -> Track { Track(title: title, artist: by, duration: long, youtubeId: "aaaaaaaaaaa") }
        Local.know([mine, Track(title: "Other", localPath: "own/2.mp3")], ["own/1.flac": "FLAC"])
        Local.wanted = true
        defer { Local.wanted = false; Local.know([], [:]) }
        #expect(Local.better(it("Flashing Lights", "Kanye West, Dwele", 238)) == "own/1.flac" && Local.lossless(it("Flashing Lights", "Kanye West", 237)) == "FLAC" && Local.lossless(mine) == "FLAC" && Local.losslessCount == 1)
        #expect(Local.better(it("Flashing Lights (Live)", "Kanye West", 237)) == nil && Local.better(it("Flashing Lights", "Lil Wayne", 237)) == nil && Local.better(it("Flashing Lights", "Kanye West", 260)) == nil)
        Local.wanted = false
        #expect(Local.better(it("Flashing Lights", "Kanye West", 238)) == nil && Local.lossless(mine) == nil)
    }
    @Test func wordsChangeWithTheNumber() {
        for (n, word) in [("1", "песня"), ("2", "песни"), ("4", "песни"), ("5", "песен"), ("0", "песен"), ("11", "песен"), ("21", "песня"), ("111", "песен"), ("1\u{202f}001", "песня"), ("1.5", "песни"), ("1.2M", "песен"), ("−3", "песни")] {
            #expect(fill("{0} {0:песня|песни|песен}", 0, n) == "\(n) \(word)")
        }
        #expect(tf("{0} songs", 2) == "2 songs")
    }
    /// Every language has the same texts, and whatever is put in, nothing of the forms is left to be seen.
    @Test func everyLanguageIsWhole() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("App/Languages")
        func words(_ n: String) throws -> [String: String] { Dictionary(try Json.parse(Data(contentsOf: dir.appendingPathComponent(n))).map.map { ($0.key, $0.value.str ?? "") }, uniquingKeysWith: { $1 }) }
        let all = Lang.all.map(\.0).filter { $0 != "en" }
        for pre in ["", "android-", "ios-"] {
            let keys = Set(try words("\(pre)\(all[0]).json").keys)
            for c in all {
                let w = try words("\(pre)\(c).json")
                #expect(Set(w.keys) == keys, "\(pre)\(c): \(keys.symmetricDifference(w.keys).prefix(5))")
                for (k, v) in w { let done = (0...4).reduce(v) { fill($0, $1, "7") }; #expect(!done.contains { "{}|".contains($0) } && !v.isEmpty, "\(c): \(k): \(done)") }
            }
        }
    }
}
