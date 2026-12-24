// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

@testable import Core
import Foundation
import Testing

struct Texts {
    @Test func jsonIsReadAndWritten() throws {
        let j = try Json.parse(#"{"b":[1,2.5,-3e2,true,null],"a":{"x":"tab\tquote\"é😀 é"},"big":9007199254740993}"#)
        #expect(j["b"][0].int == 1 && j["b"][1].num == 2.5 && j["b"][2].num == -300 && j["b"][3].bool == true && j["b"][4].isNull)
        #expect(j["a"]["x"].str == "tab\tquote\"é😀 é")
        #expect(j["big"].long == 9_007_199_254_740_993)
        #expect(j["nothing"]["at"][7]["all"].str == nil)
        #expect(j.map.map(\.key) == ["b", "a", "big"], "the order stays")
        #expect(try Json.parse(j.written).written == j.written)
        #expect(j.at("/b/1").num == 2.5 && j.find("x")?.str?.hasPrefix("tab") == true)
        #expect(j.with(obj(["b": 1, "c": "new"])).written.contains(#""b":1,"a""#))
        for bad in ["", "{", "[1,", "{\"a\" 1}", "nul", "[1]x", "\"open"] { #expect(throws: (any Error).self) { try Json.parse(bad) } }
    }
    @Test func lengths() {
        #expect(span(192.345) == "00:03:12.3450000" && span(192) == "00:03:12" && span("00:03:12.3450000") == 192.345 && span(nil as String?) == 0)
        #expect(clock(0) == "0:00" && clock(61.9) == "1:01" && clock(3725) == "1:02:05" && clock(.nan) == "0:00")
    }
    @Test func namesOfSongs() {
        #expect(cleanTitle("Song (feat. X) - Remastered 2011") == "Song" && cleanTitle("(Intro)") == "(Intro)" && cleanTitle("A [Live]") == "A")
        #expect(squash("¥$ Beyoncé & JAY‐Z 99") == "beyoncéjayz99")
    }
    @Test func whoIsOnASong() {
        #expect(names("Kanye West, Ty Dolla $ign & Playboi Carti feat. Rich The Kid") == ["Kanye West", "Ty Dolla $ign", "Playboi Carti", "Rich The Kid"])
        #expect(names("Tyler, The Creator & A$AP Rocky") == ["Tyler, The Creator", "A$AP Rocky"])
        #expect(names("Bob Marley & The Wailers") == ["Bob Marley & The Wailers"])
        #expect(Not.split("Simon & Garfunkel") == ["Simon & Garfunkel"])
        #expect(Not.split("Bob Marley & The Wailers") == ["Bob Marley & The Wailers"])
        #expect(Not.split("Drake & The Weeknd") == ["Drake", "The Weeknd"])
        #expect(Not.split("A, B & C ft. D") == ["A", "B", "C", "D"])
    }
    @Test func aSongKeepsItsShape() throws {
        let t = Track(title: "T", artist: "A, B", album: "L", duration: 61.5, spotifyId: "s1", explicit: true, image: "i", youtubeId: "y", artists: [Credit(name: "A", id: "UC1"), Credit(name: "B", id: nil)])
        #expect(Track(try Json.parse(t.json.written)) == t && t.key == "sp:s1" && t.everyone.count == 2)
        #expect(Track(title: "T", artist: "A", album: "YouTube", youtubeId: "y").key == "yt:y" && Track(title: "T", artist: "A").key == "a|t" && Track(localPath: "own/X.mp3").key == "file:own/x.mp3")
    }
    @Test func sums() {
        #expect(sha1(Array("abc".utf8)).map { String(format: "%02x", $0) }.joined() == "a9993e364706816aba3e25717850c26c9cd0d89d")
        #expect(Presets.forId("abc", "N") == "wave:5:186|N" && Presets.forId("4f3a9c0011223344", "N") == "wave:1:96|N" && Presets.forId("PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf", "N") == "wave:3:318|N", "the same covers as in every Yield")
    }
    @Test func settingsComeBackAsTheyWere() throws {
        var s = Settings(try Json.parse(#"{"Look":"halftone","Speed":1.25,"PitchFollows":true,"SomethingOnlyTheDesktopKnows":[1,2],"Taste":{"Fresh":80,"Styles":{"Pop":"more"}}}"#))
        #expect(s.halftone && s.sound.style == "nightcore" && s.taste.fresh == 80 && s.taste.styles == ["Pop": "more"] && s.libraryAll.count == 6)
        s.coverSize = 70
        let j = try Json.parse(s.json.written)
        #expect(j["SomethingOnlyTheDesktopKnows"][1].int == 2 && j["Speed"].num == 1.25)
        #expect(Settings(j) == s)
        #expect(Settings().themed(ColorTheme.all[0]).backdropMode == "color" && Settings().themed(nil).themeId == "dynamic")
    }
}

struct Addresses {
    @Test func linksAreUnderstood() {
        #expect(Links.parse("Listen to this: https://open.spotify.com/intl-de/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc") == .spotify(kind: "playlist", id: "37i9dQZF1DXcBWIGoYBM5M"))
        #expect(Links.parse("spotify:album:123") == .spotify(kind: "album", id: "123"))
        #expect(Links.parse("https://music.apple.com/us/album/graduation/1451901307?i=1451901482") == .apple(kind: "song", url: "https://music.apple.com/us/album/graduation/1451901307", song: "1451901482"))
        #expect(Links.parse("https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb") == .apple(kind: "playlist", url: "https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb", song: ""))
        #expect(Links.parse("https://music.youtube.com/watch?v=dQw4w9WgXcQ&si=x") == .video("dQw4w9WgXcQ"))
        #expect(Links.parse("https://music.youtube.com/playlist?list=PLabc") == .playlist("PLabc"))
        #expect(Links.parse("https://www.deezer.com/en/album/302127") == .deezer(kind: "album", id: "302127"))
        #expect(Links.parse("https://soundcloud.com/artist/sets/list") == .soundCloud(kind: "playlist", url: "https://soundcloud.com/artist/sets/list"))
        #expect(Links.parse("https://music.amazon.com/albums/B0ABCDEFGH?trackAsin=B0HGFEDCBA") == .amazon(kind: "song", url: "https://music.amazon.com/tracks/B0HGFEDCBA"))
        for no in ["hello", "https://example.com/x/y", "https://open.spotify.com/", "https://soundcloud.com/discover/x", ""] { #expect(Links.parse(no) == nil) }
    }
}

struct Lyric {
    @Test func lines() {
        let l = LyricsFinder.parseLrc("[ti:x]\n[00:10.00]Hello there world\n[00:14.50]\n[00:20.00]<00:20.00>One <00:20.50>two\n[00:25.00]End")
        #expect(l.map(\.isBreak) == [true, false, true, false, false])
        #expect(l[1].words.map(\.text) == ["Hello ", "there ", "world "] && l[1].time == 10 && l[1].wordTimed == false)
        #expect(l[3].wordTimed && l[3].words[1].start == 20.5 && l[3].words[1].end == 25)
    }
    @Test func words() {
        let l = LyricsFinder.parseYrc("[10000,2000](10000,500,0)How(10500,500,0)to(11000,1000,0)go\n[30000,1000](30000,1000,0)Again", "[00:10.00]How to go\n[00:30.00]Again")
        #expect(l.map(\.isBreak) == [true, false, true, false])
        #expect(l[1].text == "How to go" && l[1].words.map(\.text) == ["How ", "to ", "go"] && l[1].words[2].start == 11)
    }
    @Test func theLightFlowsWithTheWords() {
        // "I've been tryna call", as it's sung, with a word that's held at the end, on a screen that's drawn 120 times a second.
        let words: [Sung.Piece] = [.init(start: 27.39, end: 27.6, from: 0, to: 70), .init(start: 27.6, end: 27.78, from: 70, to: 150), .init(start: 27.78, end: 28.3, from: 150, to: 240), .init(start: 28.52, end: 30.1, from: 240, to: 300)]
        let s = Sung(words, soft: 34)
        var last = s.front(27), pace = 0.0, jump = 0.0
        #expect(last == -17 && s.isAhead(27.1) && !s.isOver(30.3) && s.isOver(30.6))
        for k in 1...480 {
            let x = s.front(27 + Double(k) / 120), d = x - last
            #expect(d >= -1e-9, "it never goes back")
            jump = max(jump, abs(d - pace)); pace = d; last = x
        }
        #expect(last == 317 && jump < 1.4, "its pace changes softly: \(jump)")
        for w in words { #expect(abs(s.front((w.start + w.end) / 2) - (w.from + w.to) / 2) < 14, "it's in the word that's sung") }
        // The other way round, for what's written from right to left.
        #expect(Sung([.init(start: 1, end: 2, from: 100, to: 0)], soft: 20).front(0) == 110)
    }
    @Test func wordsComeUpSoftly() {
        for long in [0.08, 0.2, 0.5, 1.0, 2.4] {
            var last = 0.0, pace = 0.0
            for k in 0...600 {
                let u = Sung.up(9.9 + Double(k) / 120, 10, long), d = u - last
                #expect(d >= 0 && d < 0.04 && abs(d - pace) < 0.0121, "\(long) s: no step can be seen, \(d) after \(pace)")
                pace = d; last = u
            }
            #expect(Sung.up(9.9, 10, long) == 0 && Sung.up(10 + max(long, 0.45), 10, long) > 0.93 && last > 0.999)
        }
        #expect(Sung.glow(10.5, 10, 0.4) == 0 && Sung.glow(11, 10, 2) == 1 && Sung.glow(10.001, 10, 2) < 0.001)
    }
    @Test func notesAreLeftOut() {
        let l = LyricsFinder.clean(LyricsFinder.parseLrc("[00:01.00][Verse 1: Common]\n[00:02.00]Produced by: Somebody\n[00:03.00]I sing &amp; you\n[00:05.00]纯音乐，请欣赏"))
        #expect(l.filter { !$0.isBreak }.map(\.text) == ["I sing & you"])
        #expect(LyricsFinder.clean(LyricsFinder.parseLrc("[00:00.00]纯音乐，请欣赏")).isEmpty)
        #expect(LyricsFinder.even([Word(text: " a\u{a0}long line", start: 0, end: 9)]).map(\.text) == ["a ", "long ", "line"])
    }

    /// Like the real one: what's empty at the start of a text is dropped.
    private func loud(_ s: String) -> String { String(s.drop { $0 == "\n" }).uppercased() }
    @Test func translationsStayInTheirPlace() async throws {
        #expect(try await LyricsFinder.inPlace(["", "one", " ", "two ", "three", ""]) { loud($0) } == ["", "ONE", "", "TWO", "THREE", ""])
        let asked = Guarded<[Int]>([]), lines = (0..<95).map { $0 % 40 == 0 ? "" : "line \($0)" }
        #expect(try await LyricsFinder.inPlace(lines) { s in asked.with { $0.append(s.filter { $0 == "\n" }.count + 1) }; return loud(s) } == lines.map { $0.uppercased() })
        #expect(asked.value == [40, 40, 12])
        #expect(try await LyricsFinder.inPlace(["a", "b", "c", "d"]) { s in s.filter { $0 == "\n" }.count == 3 ? s.replacingOccurrences(of: "a\nb", with: "a b") : loud(s) } == ["A", "B", "C", "D"])
    }
}

struct NewVersions {
    private let from = "https://github.com/YesD3v/yield-ios/releases/download/"
    private func release(_ tag: String, name: String = "Yield.ipa", url: String? = nil, draft: Bool = false, early: Bool = false) -> Json {
        obj(["tag_name": tag, "name": "Yield \(tag.dropFirst()) — something new", "published_at": "2026-12-24T10:00:00Z", "draft": draft, "prerelease": early, "html_url": "https://x", "body": "Download it.\n\n## New in this build\n- **\(tag)** has news\n\nSHA-256: `abc`",
             "assets": Json.array([obj(["name": name, "size": 100, "browser_download_url": url ?? "\(from)\(tag)/\(name)"])])])
    }
    @Test func versionsAreNumbers() {
        #expect(Version.newer("v2026.12.19.2", than: "2026.12.19") && Version.newer("2026.12.19", than: "2026.12.9") && Version.newer("2027.1.1", than: "2026.12.31.4"))
        #expect(!Version.newer("v2026.12.19", than: "2026.12.19") && !Version.newer("2026.12.18", than: "2026.12.19") && !Version.newer("v2026.12.24", than: "2026.12.24 dev"))
    }
    @Test func theNewestIsPicked() throws {
        let all = Json.array(["v2026.12.20", "v2026.12.21", "v2026.12.19", "v2026.12.1"].map { release($0) }), v = try #require(Version.pick(all, mine: "2026.12.19", from: from))
        #expect(v.tag == "v2026.12.21" && v.title == "Yield 2026.12.21" && v.tagline == "something new" && v.behind == 2)
        #expect(v.notes.contains("v2026.12.20") && !v.notes.contains("SHA-256") && !v.notes.contains("Download it"))
        #expect(Version.pick(all, mine: "2026.12.21", from: from) == nil && Version.pick(.none, mine: "2026.12.21", from: from) == nil)
    }
    @Test func onlyTheRightFilesCount() {
        func with(_ r: Json) -> Version? { Version.pick(.array([r]), mine: "2026.12.19", from: from) }
        #expect(with(release("v2027.1.1")) != nil && with(release("v2027.1.1", name: "yield-2027.ipa")) != nil)
        #expect(with(release("v2027.1.1", name: "Yield.apk")) == nil && with(release("v2027.1.1", url: "https://github.com/someone/else/releases/download/v1/x.ipa")) == nil)
        #expect(with(release("v2027.1.1", draft: true)) == nil && with(release("v2027.1.1", early: true)) == nil)
    }
    @Test func whatIsNewByAnArtist() {
        let page = { (all: [(String, String, String)]) in [Shelf(title: "Albums", items: all.map { Tile(kind: .album, title: $0.0, subtitle: $0.1, id: $0.2) })] }, now = "2026-12-24T10:00:00Z", a = Followed(id: "UC1", name: "A", image: nil, chosen: true)
        let (first, none) = News.compare(a, page([("Old", "Album · 2019", "MPRE1")]), now)
        #expect(none.isEmpty && first.seen.contains("MPRE1"), "the first look only remembers")
        let (then, found) = News.compare(first, page([("New", "Single · 2026", "MPRE2"), ("Older", "Album · 2015", "MPRE3"), ("Old", "Album · 2019", "MPRE9")]), now)
        #expect(found.map(\.title) == ["New"] && found[0].kind == "Single" && News.compare(then, page([("New", "Single · 2026", "MPRE2")]), now).1.isEmpty)
    }
}

struct Looks {
    @Test func colors() {
        let h = hslOf(RGB(1, 0, 0))
        #expect(h.h == 0 && h.s == 1 && h.l == 0.5 && RGB("#DFF5CB")?.text == "#DFF5CB" && RGB("nope") == nil)
        #expect(hsvOf(hsv(200, 0.5, 0.8)).h.rounded() == 200)
        // A red square on black is red; a grey one is no color at all.
        func square(_ c: UInt32) -> Pixels { Pixels((0..<2304).map { i in (12..<36).contains(i % 48) && (12..<36).contains(i / 48) ? c : 0xFF000000 }, 48, 48) }
        #expect(mainColor(square(0xFFE02020)).map { $0.much > 0.9 && hslOf($0.color).h < 5 } == true && mainColor(square(0xFF808080)) == nil)
        let m = mood(square(0xFF2040E0))
        #expect(m.nine.count == 9 && m.nine[4].b > m.nine[4].r && m.nine.allSatisfy { hslOf($0).l <= 0.481 }, "dark enough for white words")
    }
    @Test func dotsAreAsBrightAsThePicture() {
        // Dark on the left, bright on the right, and the ground darker further down.
        let p = Covers.dotted(198, 360) { u, _ in u }
        func bright(_ x: Range<Int>, _ y: Range<Int>) -> Double { var sum = 0.0; for j in y { for i in x { let (r, g, b) = p.rgb(j * p.w + i); sum += Double(r + g + b) } }; return sum / Double(x.count * y.count) }
        let q = p.w / 4
        #expect(bright(3 * q..<p.w, 0..<q) > 1.4 * bright(0..<q, 0..<q) && bright(0..<q, 0..<q) > bright(0..<q, p.h - q..<p.h))
        #expect(Set(p.data).count > 400)
    }
    @Test func coversAreMade() {
        for s in 0..<Presets.STYLES { let p = Presets.paint(s, 212, false, 64); #expect(p.data.count == 4096 && Set(p.data).count > 40, "style \(s) shows something") }
        #expect(Covers.mix(nil, 30, 300).w == 300 && Covers.list("PLx", false, 300).data == Covers.list("PLx", false, 300).data)
        #expect(Covers.breakLines("Late night drive", 3) { l in Double(100 / l.map(\.count).max()!) } == ["LATE", "NIGHT", "DRIVE"])
        var used: [Double] = []
        #expect([210.0, 212, nil].map { Covers.pickHue($0, &used) } == [210, 52, 342])
    }
}
