// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

@testable import Core
import Foundation
import Testing

/// Asks the real services, to see whether what they answer is still understood. Only when it's wanted: `LIVE=1 swift test --filter Live`.
/// (YouTube doesn't give its songs to the computers of big companies, so there's no playing from there.)
@Suite(.enabled(if: ProcessInfo.processInfo.environment["LIVE"] != nil), .serialized) struct Live {
    init() {
        let t = FileManager.default.temporaryDirectory.appendingPathComponent("live")
        Store.open(data: t.appendingPathComponent("data"), local: t.appendingPathComponent("local"))
        Store.speak = { print("   log: \($0)") }
        Yt.open(Store.local)
    }
    private func line(_ s: Track) -> String { "\(s.title) | \(s.artist) | \(s.album) | \(clock(s.duration)) | \(s.explicit.map { $0 ? "E" : "-" } ?? "?") | \(s.youtubeId ?? s.spotifyId ?? "no id") | \(s.image == nil ? "no cover" : "cover") | artist \(s.artistId ?? "-") album \(s.albumId ?? "-") \(s.plays)" }
    private func show(_ p: Page) {
        print("   \(p.title) | \(p.subtitle) | \(p.year) | \(p.kept.map { "\($0.kind) \($0.id) by \($0.owner)" } ?? "not to keep") | \(p.songs.count) songs | cover \(p.image != nil) banner \(p.banner != nil) | \(p.numbers.map { "\($0.number) \($0.what)" }) | bio \(p.bio.count) | radio \(p.radio != nil) | all \(p.allSongsId ?? "-")")
        for s in p.songs.prefix(2) { print("     \(line(s))") }
        for s in p.shelves { print("     [\(s.title)] \(s.items.count) \(s.items.first.map { "\($0.kind) \($0.title) | \($0.subtitle) | \($0.id ?? "-")" } ?? "") more \(s.moreId ?? "-")") }
    }

    @Test func search() async throws {
        let s = try await Ytm.searchSongs("flashing lights kanye west")
        for x in s.prefix(3) { print("   \(line(x))") }
        #expect(s.count >= 10 && s[0].title.lowercased().contains("flashing lights") && s[0].duration > 200 && s[0].youtubeId?.count == 11 && s[0].artistId?.hasPrefix("UC") == true && s[0].image != nil)
        let all = try await Ytm.searchAll("daft punk")
        print("   all: \(all.map { "\($0.kind) \($0.title) | \($0.subtitle)" })")
        #expect(all.first?.kind == .artist && all.contains { $0.kind == .album } && all.contains { $0.kind == .playlist } && all.allSatisfy { $0.image != nil && $0.id != nil })
        for (n, t) in [("artists", await Ytm.searchArtists("daft punk")), ("albums", await Ytm.searchAlbums("random access memories")), ("playlists", await Ytm.searchPlaylists("chill"))] {
            print("   \(n): \(t.prefix(3).map { "\($0.title) | \($0.subtitle) | \($0.id ?? "-")" })")
            #expect(!t.isEmpty && t.allSatisfy { !$0.title.isEmpty && $0.id != nil })
        }
    }
    @Test func pages() async throws {
        let a = try #require(await Ytm.findArtist("The Weeknd")), page = try await Ytm.artist(a.id!)
        show(page)
        #expect(page.isArtist && page.title == "The Weeknd" && page.songs.count >= 5 && page.shelves.count >= 3 && page.radio != nil && page.kept?.id.hasPrefix("UC") == true && !page.bio.isEmpty)
        let album = try #require(await Ytm.findAlbum("Discovery", "Daft Punk")), p = try await Ytm.album(album.id!)
        show(p)
        #expect(p.title == "Discovery" && p.songs.count == 14 && p.year == "2001" && p.kept?.kind == .musicAlbum && p.songs[0].title == "One More Time")
        // (Every second song of this one has a video.)
        let filmed = try await Ytm.album("MPREb_KCNeTnK02S7")
        show(filmed)
        #expect(filmed.songs.count == 14 && filmed.songs[2].youtubeId == "2ulp_AMut14" && filmed.songs[8].youtubeId == "cxKs2b5lRsA")
        let parts = Guarded(0), list = try await Ytm.playlist("RDCLAK5uy_kmPRjHDECIcuVwnKsx2Ng7fyNgFKWNJFs", 300) { _ in parts.with { $0 += 1 } }
        show(list)
        #expect(list.songs.count >= 40)
        let radio = try await Ytm.radio(p.songs[0].youtubeId, nil, 30)
        print("   radio: \(radio.prefix(4).map(\.title))")
        #expect(radio.count >= 20)
        let moods = try await Ytm.moods()
        print("   moods: \(moods.count) \(moods.prefix(4).map(\.title))")
        #expect(moods.count > 20)
        show(try await Ytm.browse(moods[0].id!, moods[0].params))
        let top = try await Ytm.topArtists("de")
        print("   top artists: \(top.prefix(4).map { "\($0.title) \($0.subtitle)" })")
        #expect(top.count >= 10)
    }
    @Test(arguments: ["https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M", "https://open.spotify.com/album/4SZko61aMnmgvNhfhgTuD3", "https://open.spotify.com/track/5TRPicyLGbAF2LGBFbHGvO", "https://music.apple.com/us/album/random-access-memories/617154241",
        "https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb", "https://www.deezer.com/en/album/302127", "https://www.deezer.com/en/playlist/908622995", "https://link.deezer.com/s/33OD5uepaUDwr831flUVV", "https://soundcloud.com/forss/flickermood", "https://music.youtube.com/playlist?list=RDCLAK5uy_kmPRjHDECIcuVwnKsx2Ng7fyNgFKWNJFs"])
    func imports(_ url: String) async throws {
        let p = try await Links.open(try #require(Links.parse(url))) { a, b in if a == b { print("   all \(b) in") } }
        show(p)
        #expect(!p.songs.isEmpty && p.songs.allSatisfy { !$0.title.isEmpty })
    }
    @Test func lyrics() async throws {
        for (title, artist, long) in [("Blinding Lights", "The Weeknd", 200.0), ("Stronger", "Kanye West", 312), ("One More Time", "Daft Punk", 320)] {
            let l = try await LyricsFinder.fetch(Track(title: title, artist: artist, duration: long), long, nil)
            for x in l { print("   \(title): \(x.from), kind \(x.kind), \(x.lines.count) lines, \(x.lines.filter(\.wordTimed).count) by word: \(x.lines.first { !$0.isBreak }.map { "\($0.time ?? -1) \($0.words.prefix(4).map(\.text))" } ?? "")") }
            #expect(l.contains { $0.lines.count > 20 })
        }
        // (Google turns some of the big computers away.)
        do { let g = try await LyricsFinder.translate(["Good morning", "", "How are you?"], "de"); print("   \(g)"); #expect(g.count == 3 && g[0].hasPrefix("Guten")) } catch Trouble.status(429) { print("   Google wouldn't translate from here") }
    }
    @Test func home() async throws {
        let heard = [("Flashing Lights", "Kanye West"), ("Stronger", "Kanye West"), ("Blinding Lights", "The Weeknd"), ("One More Time", "Daft Punk"), ("HUMBLE.", "Kendrick Lamar"), ("Levitating", "Dua Lipa")].enumerated().flatMap { i, s in
            (0..<(6 - i)).map { Listen(key: "\(s.1)|\(s.0)".lowercased(), title: s.0, artist: s.1, at: Store.at(Date().addingTimeInterval(-Double($0 * 86_400 + i * 3600))), fraction: 1, seconds: 200) } }
        let since = Date(), h = try await Home.build(heard, [], [], Taste(), seed: 7)
        print("   built in \(Date().timeIntervalSince(since)) s; fresh \(h.fresh.count), similar \(h.similar.prefix(6))")
        for s in h.shelves { print("     [\(s.title)] \(s.items.count): \(s.items.prefix(3).map { "\($0.title) (\($0.tracks.count)) \($0.image?.prefix(40) ?? "no cover")" })") }
        #expect(h.shelves.first?.title == "Your Mixes" && h.shelves.count >= 5 && !h.myMix.isEmpty)
        #expect(Home(try Json.parse(h.json.written)).shelves == h.shelves)
        let c = await Explore.fetch("us", nil), e = Explore.arrange(c, heard, h)
        print("   explore: \(c.albums.count) albums, \(c.artists.count) artists, \(c.moods.count) moods; \(e.spots.map { "\($0.tile.title) | \($0.kind) | \($0.out) | \($0.style)" }.prefix(3)); \(e.rows.map { "\($0.title) \($0.items.count)" }); \(e.lists.prefix(4).map(\.name))")
        #expect(e.spots.count == 6 && e.rows.count >= 3)
        #expect(try await Links.embedSongs(Explore.LISTS[0].playlist).count >= 20)
    }
    @Test func playing() async {
        // What it says when it's turned away.
        for t in [Track(title: "Blinding Lights", artist: "The Weeknd", duration: 200)] {
            do {
                let s = try await Yt.audio(t)
                if case .coming(let f) = s { for _ in 0..<40 where !f.canStart(1) && f.failed == nil { try? await Task.sleep(nanoseconds: 100_000_000) }; print("   \(f.id).\(f.ext) \(f.length) bytes, \(f.seconds) s, \(f.available) here, failed \(f.failed.map { "\($0)" } ?? "no")") }
            } catch { print("   \(said(error)); known as \(Yt.known(t) ?? "nothing")") }
        }
    }
    @Test func piecesStayInOrder() async throws {
        // A few megabytes, once in one piece and a few times as they come.
        let url = "https://github.com/YesD3v/yield-android/releases/latest/download/Yield.apk", whole = try await Net.bytes(url)
        #expect(whole.count > 1 << 20)
        for _ in 0..<5 {
            let got = Guarded(Data())
            try await Pour.shared.run(Net.request(url), accept: { $0 == 200 }) { d in got.with { $0.append(d) }; return true }
            #expect(got.value == whole)
        }
    }
}
