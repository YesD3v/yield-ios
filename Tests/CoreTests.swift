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
    @Test func shareLinksLeadWhereTheyEndUp() {
        // The page of a Deezer playlist names the one who made it first: that isn't what was shared.
        #expect(Links.landed("https://www.deezer.com/en/playlist/1234567890?host=66", "\"https://www.deezer.com/en/profile/987654321\"") == .deezer(kind: "playlist", id: "1234567890"))
        #expect(Links.landed("https://www.deezer.com/en/artist/687?host=1", "\"https://www.deezer.com/en/album/1\"") == nil)
        #expect(Links.landed("https://www.deezer.com/deezer-links-404", "\"https://www.deezer.com/search/\"") == nil)
        #expect(Links.landed("https://spotify.app.link/aB3dE5fG7hJ?_p=c2", "\"https://open.spotify.com/\" \"https://open.spotify.com/playlist/0aB1cD2eF3gH4iJ5kL6mN7?si=s1\"") == .spotify(kind: "playlist", id: "0aB1cD2eF3gH4iJ5kL6mN7"))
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

/// What counts as made with AI: only what YouTube says, and never what it didn't answer.
struct MadeWithAi {
    private func song(_ video: String, _ artist: String, album: String? = nil) -> Track { Track(title: "A song", artist: "Name of \(artist)", youtubeId: video, artistId: artist, albumId: album ?? "album of \(artist)") }

    @Test func whatYouTubeSays() throws {
        func of(_ badges: String) throws -> Json { try Json.parse(#"{"currentVideoEndpoint": {"watchEndpoint": {"videoId": "RyVRsPHyXfw"}}, "playerOverlays": {"playerOverlayRenderer": \#(badges)}}"#) }
        let ai = try of(#"{"subtitleBadges": [{"musicInlineBadgeRenderer": {"label": {"runs": [{"text": "AI"}]}}}]}"#)
        #expect(Ai.read(ai, "RyVRsPHyXfw") == true)
        #expect(Ai.read(try of(#"{"subtitleBadges": [{"musicInlineBadgeRenderer": {"onTap": {"elementsCommand": {"showActionSheetCommand": {"sheetId": "ai_label"}}}, "label": {"runs": [{"text": "KI"}]}}}]}"#), "RyVRsPHyXfw") == true)
        #expect(Ai.read(try of("{}"), "RyVRsPHyXfw") == false)
        #expect(Ai.read(try of(#"{"subtitleBadges": [{"musicInlineBadgeRenderer": {"label": {"runs": [{"text": "E"}]}}}]}"#), "RyVRsPHyXfw") == false)
        // Another song, or nothing: that's no answer, and never "not AI".
        #expect(Ai.read(ai, "J7p4bzqLvCw") == nil && Ai.read(obj([:]), "RyVRsPHyXfw") == nil)
    }

    @Test func whoCounts() throws {
        var k = Ai.Known(own: { ["UClisted"] })
        // The list only counts when it's wanted.
        #expect(k.song(song("v0", "UClisted"), "v0") == nil)
        k.want(true)
        #expect(k.song(song("v0", "UClisted"), "v0") == .list && k.song(song("v0", "UChuman"), "v0") == nil)
        k.want(false)
        #expect(k.song(song("v0", "UClisted"), "v0") == nil)
        // One or two songs with a label are only these songs. From three on it's the artist.
        for (n, v) in ["a", "b", "c"].enumerated() {
            let new = k.learn(song(v, "UCband"), v, true, 100)
            #expect(new)
            #expect(k.song(song(v, "UCband"), v) == .youTube)
            #expect(k.song(song("z", "UCband", album: "another"), "z") == (n == 2 ? .others : nil))
            // On the same album two are enough, but not for somebody else's song on it.
            #expect(k.song(song("z", "UCband"), "z") == (n >= 1 ? .others : nil))
            #expect(k.song(song("z", "UChuman", album: "album of UCband"), "z") == nil)
        }
        #expect(k.named("name of ucband") && !k.named("Somebody"))
        #expect(k.album("album of UCband", single: false) && !k.album("album of UChuman", single: true))
        // YouTube has no label for this one: then it isn't, and nothing is concluded for the others any more.
        let nothing = !k.learn(song("z", "UCband"), "z", false, 100)
        #expect(nothing)
        #expect(k.song(song("z", "UCband"), "z") == nil && k.song(song("y", "UCband"), "y") == nil && !k.album("album of UCband", single: false))
        #expect(k.song(song("a", "UCband"), "a") == .youTube)
        // A single has only one song.
        _ = k.learn(song("s", "UCone"), "s", true, 100)
        #expect(!k.album("album of UCone", single: false) && k.album("album of UCone", single: true))
        // All of it is still known after a restart.
        var again = Ai.Known(try Json.parse(k.json.written))
        #expect(again.songs("UCband") == (3, 1) && again.song(song("a", "UCband"), "a") == .youTube && !again.asks("z", song("z", "UCband"), 100))
        // What somebody said isn't, isn't.
        again.fine.insert("UCband")
        #expect(again.song(song("a", "UCband"), "a") == nil)
        #expect(Ai.Known(try Json.parse(again.json.written)).song(song("a", "UCband"), "a") == nil)
    }

    @Test func whatIsAsked() {
        var k = Ai.Known()
        func asks(_ v: String, _ artist: String, _ today: Int) -> Bool { k.asks(v, song(v, artist), today) }
        #expect(asks("v", "UCa", 100))
        _ = k.learn(song("v", "UCa"), "v", false, 100)
        #expect(!asks("v", "UCa", 100) && asks("v", "UCa", 100 + Ai.AGAIN))
        // Asked again, it isn't counted twice. Three songs without a label: the others of that artist needn't be asked for.
        _ = k.learn(song("v", "UCa"), "v", false, 130)
        #expect(k.songs("UCa") == (0, 1))
        for v in ["w", "x"] { _ = k.learn(song(v, "UCa"), v, false, 130) }
        #expect(!asks("y", "UCa", 130) && asks("y", "UCb", 130))
        // A song that doesn't know the artist's channel goes by the name.
        #expect(!k.asks("y", Track(title: "Y", artist: "Name of UCa", youtubeId: "y"), 130) && k.asks("y", Track(title: "Y", artist: "Name of UCb", youtubeId: "y"), 130))
        // Nor after five that all have it.
        for n in 1...5 { #expect(asks("y", "UCb", 130)); _ = k.learn(song("b\(n)", "UCb"), "b\(n)", true, 130) }
        #expect(!asks("y", "UCb", 130))
    }

    @Test func whatWasLookedForComesFirst() {
        var k = Ai.Known(), line = Ai.Line()
        func put(_ v: String, _ artist: String, _ lookedFor: Bool) { line.seen.insert(v); line.waiting.insert(Ai.Wait(video: v, song: song(v, artist), lookedFor: lookedFor), at: 0) }
        func next() -> String? { line.next(k, 1000, 100)?.video }
        for (v, a, l) in [("own1", "UCa", false), ("own2", "UCa", false), ("own3", "UCb", false), ("found1", "UCc", true), ("found2", "UCc", true), ("found3", "UCd", true)] { put(v, a, l) }
        // One of each artist at a time, what was looked for before the rest.
        let first = (0..<5).map { _ in next() }
        #expect(first == ["found3", "found2", "own3", "own2", nil])
        line.flying = []
        // An artist whose songs say enough isn't asked about any more.
        for v in ["c1", "c2", "c3"] { _ = k.learn(song(v, "UCc"), v, false, 100) }
        let left = next()
        #expect(left == "own1" && line.waiting.isEmpty)
        // Your own songs never take all of it: there's room left for what's looked for.
        line.flying = []
        line.asked = (0..<Ai.OWN).map { _ in (1000, false) }
        put("own4", "UCe", false); put("found4", "UCf", true)
        let (found, none) = (next(), next())
        #expect(found == "found4" && none == nil && !line.seen.contains("own4"))
        line.asked = (0..<Ai.MOST).map { _ in (1000, true) }
        put("found5", "UCg", true)
        let (full, open, wait) = (next(), line.open(true, 1000), line.wait(1060))
        #expect(full == nil && !open && wait == 30)
        let (again, no) = (line.open(true, 1000 + 31 * 60), line.wait(1000 + 31 * 60))
        #expect(again && no == nil)
    }

    /// The numbers are the desktop's, so a file from there is understood.
    @Test func theSameFileAsOnTheDesktop() throws {
        #expect(Ai.hash("") == 14_695_981_039_346_656_037 && Ai.hash("a") == 12_638_187_200_555_641_996)
        let k = Ai.Known(try Json.parse(#"{"made":{"RyVRsPHyXfw":{"artist":"UCx","name":"X","album":null}},"not":{"12638187200555641996":20814},"none":{},"fine":[],"artists":[],"listed":0}"#))
        #expect(k.song(song("RyVRsPHyXfw", "UCx"), "RyVRsPHyXfw") == .youTube && !k.asks("a", song("a", "UCz"), 20815))
    }

    @Test func settingsStay() throws {
        let d = Taste(.none)
        #expect(d.aiHide && d.aiTag && !d.aiList)
        var t = Taste()
        t.aiHide = false; t.aiTag = false; t.aiList = true
        #expect(Taste(try Json.parse(t.json.written)) == t)
    }
}

/// YouTube isn't asked for everything at once.
@Suite struct PaceTests {
    /// A playlist with 400 songs, the most that's checked by itself after an import.
    @Test func aLongListIsCheckedSlowly() {
        var p = Pace(many: Yt.SEARCHES, apart: 90), at: [Int] = []
        for s in 0..<(3 * 3600) { while at.count < 400, p.wait(Double(s)) == 0 { p.asked(refused: false, Double(s)); at.append(s) } }
        #expect(at.filter { $0 == 0 }.count == Yt.SEARCHES, "the first ones right away")
        #expect(at.filter { $0 < 3600 }.count <= Yt.SEARCHES + 40)
        #expect(at.count > 100, "it goes on")
        // Two that waited for the same moment don't both go.
        let then = 3.0 * 3600 + 91, (one, two) = (p.wait(then), p.wait(then))
        #expect(one == 0 && two == 90)
        // Refused: that's it for now, whatever there is still to check.
        p.asked(refused: true, then)
        let (soon, later) = (p.wait(then + 1), p.wait(then + 1801))
        #expect(soon == nil && later != nil)
    }
}

@Suite struct CountTests {
    @Test func whatWasAskedIsCounted() {
        var c = Count()
        for (k, n, at) in [("search", 3, 0.0), ("next", 5, 1000), ("get_transcript", 1, 2000)] { for _ in 0..<n { c.add(k, at) } }
        let words = c.say(3000)
        #expect(words == "9: 5 next, 3 search, 1 other")
        let left = c.many(3700)
        #expect(left == 6, "what's older than an hour doesn't count")
    }

    /// The same words again aren't another question, and what wasn't found is asked for again.
    @Test func searchesAreKept() async {
        let asked = Guarded(0)
        for _ in 0..<3 { _ = await Ytm.lately("songs test", { (l: [String]) in !l.isEmpty }) { asked.with { $0 += 1 }; return ["one"] } }
        #expect(asked.value == 1)
        for _ in 0..<2 { _ = await Ytm.lately("songs none", { (l: [String]) in !l.isEmpty }) { asked.with { $0 += 1 }; return [] } }
        #expect(asked.value == 3)
    }
}

@Suite struct SearchTests {
    @Test func refusedSearchesRest() {
        var q = Searches()
        let (a, b) = (q.may(0), q.may(0))
        q.said(refused: true, 1); q.said(refused: true, 1) // (both were on their way)
        let (c, d) = (q.may(60), q.may(62))
        #expect(a && b && !c && d)
        q.said(refused: true, 62)
        let e = q.may(200)
        #expect(!e, "longer every time")
        #expect(q.rests(200) == 42)
        q.said(refused: true, 243)
        // Somebody taps on one song after the other for six minutes: only one search goes out.
        var out: [Double] = []
        for n in stride(from: 244.0, through: 600, by: 4) { q.knock(Searches.TAP, n); if q.may(n) { out.append(n); q.said(refused: true, n) } }
        #expect(out == [364])
        // "Try again" is a wish of its own.
        q.knock(Searches.AGAIN, 400); let f = q.may(400)
        q.knock(Searches.AGAIN, 430); let g = q.may(430)
        q.said(refused: false, 431); let h = q.may(432)
        #expect(!f && g && h && q.rests(432) == 0)
    }

    @Test func theWebsitesVersionIsTodays() {
        let day = Date(timeIntervalSince1970: 1_798_848_000 + 86_400)
        #expect(Ytm.version("WEB_REMIX", day) == "1.20270103.01.00" && Ytm.version("WEB", day) == "2.20270103.00.00")
    }

    /// A bit of everything: the best match stands on a card of its own, and what isn't an artist, an album or a playlist stays out.
    @Test func oneSearchFindsEverything() {
        func nav(_ id: String, _ kind: String) -> Json { obj(["browseEndpoint": obj(["browseId": id, "browseEndpointContextSupportedConfigs": obj(["browseEndpointContextMusicConfig": obj(["pageType": "MUSIC_PAGE_TYPE_\(kind)"])])])]) }
        func words(_ t: [String]) -> Json { obj(["runs": Json.array(t.map { obj(["text": $0]) })]) }
        func row(_ title: String, _ about: String, _ id: String, _ kind: String) -> Json {
            obj(["musicResponsiveListItemRenderer": obj(["flexColumns": Json.array([title, about].map { obj(["musicResponsiveListItemFlexColumnRenderer": obj(["text": words([$0])])]) }), "navigationEndpoint": nav(id, kind)])])
        }
        let card = obj(["musicCardShelfRenderer": obj(["title": obj(["runs": Json.array([obj(["text": "Paper Lanterns", "navigationEndpoint": nav("UCone", "ARTIST")])])]), "subtitle": words(["Artist", " • ", "2M monthly audience"])])])
        let rows = obj(["musicShelfRenderer": obj(["contents": Json.array([
            row("Night Ferry", "Album • Paper Lanterns • 2024", "MPREb_1", "ALBUM"), row("Lantern songs", "Playlist • Somebody • 71 views", "VLPL1", "PLAYLIST"), row("Paper Lanterns", "Artist • 2M monthly audience", "UCone", "ARTIST"),
            row("Slow Harbor", "Artist • 9K subscribers", "UCtwo", "ARTIST"), row("Somebody", "Profile • @somebody", "UCthree", "USER_CHANNEL"), row("Lantern talk", "Podcast • Somebody", "MPSP1", "PODCAST_SHOW_DETAIL_PAGE")])])])
        let all = Ytm.readAll(obj(["contents": Json.array([card, rows])])).map { "\($0.title) | \($0.subtitle)" }
        #expect(all == ["Paper Lanterns | 2M monthly audience", "Slow Harbor | 9K subscribers", "Night Ferry | Album · Paper Lanterns · 2024", "Lantern songs | Somebody · 71 views"])
    }
}

@Suite struct AlbumTests {
    private func song(_ title: String, _ artist: String, _ album: String) -> Track { Track(title: title, artist: artist, album: album) }

    /// A song with a music video stands on its album's page as that video: what plays is the song that's on the album, also where it was kept before.
    @Test func anAlbumPlaysItsSongsAndNotTheirVideos() {
        func row(_ id: String, _ kind: String) -> Json { obj(["musicResponsiveListItemRenderer": obj(["playlistItemData": obj(["videoId": id]), "overlay": obj(["watchEndpoint": obj(["musicVideoType": kind])])])]) }
        let films = Ytm.filmed(.array([row("v1", "MUSIC_VIDEO_TYPE_OMV"), row("a2", "MUSIC_VIDEO_TYPE_ATV"), row("v3", "MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC"), row("v4", "MUSIC_VIDEO_TYPE_OMV")]))
        #expect(films == ["v1", "v3", "v4"])
        func on(_ title: String, _ id: String) -> Track { Track(title: title, artist: "Paper Lanterns", album: "Night Ferry", youtubeId: id) }
        // (The third one stands somewhere else there, and the last one isn't there at all.)
        let same = Ytm.unfilmed([on("Harbor", "v1"), on("Tide", "a2"), on("Ferry", "v3"), on("Lost", "v4")], films, [on("Harbor", "a1"), on("Tide", "a2"), on("Bonus", "a9"), on("Ferry", "a3")])
        #expect(same == ["v1": "a1", "v3": "a3"])
        Yt.unfilm(["filmed00001": "song0000001"])
        #expect(Yt.known(on("Kept", "filmed00001")) == "song0000001")
        #expect(Yt.known(on("Another", "filmed00002")) == "filmed00002")
        #expect(Yt.known(Track(title: "Brought in as a video", artist: "x", album: "YouTube", youtubeId: "filmed00001")) == "filmed00001")
    }

    /// An album of your songs that was taken out stays out, whichever songs of it come later, and takes no other one with it.
    @Test func aHiddenAlbumStaysHidden() {
        var songs = [song("Burn", "¥$, Kanye West, Ty Dolla $ign", "VULTURES 1"), song("Carnival", "Kanye West", "VULTURES 1 (Deluxe)"), song("Hello", "Somebody Else", "Vultures 1")]
        let all = FromSongs.of(songs)
        #expect(all.count == 2, "two albums that only share a name")
        let hidden = [all.first { $0.songs.count == 2 }!.away]
        songs += [song("Paperwork", "Ty Dolla $ign, Kanye West", "VULTURES 1"), song("Paperwork 2", "Ty Dolla $ign", "VULTURES 1")]
        #expect(FromSongs.of(songs).filter { !$0.isAway(hidden) }.map(\.artist) == ["Somebody Else"])
        // Nobody on it has a name with letters in it.
        let odd = FromSongs.of([song("A", "¥$", "Odd")])[0]
        #expect(odd.isAway([odd.away]) && !odd.isAway(["odd|somebody"]))
    }
}
