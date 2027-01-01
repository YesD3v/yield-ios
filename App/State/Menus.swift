// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

// What can be done with something: with a song, a whole list, a tile. The phone draws the menus.
extension Yield {
    private func toggleItem(_ on: Bool, _ a: String, _ b: String) -> String { t(on ? a : b) }

    func menu(_ s: Track, inPlaylist: String? = nil) -> [Entry] {
        let on = isLiked(s), pin = "song:\(s.key)", who = s.everyone
        var out: [Entry] = [.pair(.act(on ? "heart.fill" : "heart", t(on ? "Remove from Liked Songs" : "Add to Liked Songs"), on: on) { [self] in toggleLike(s) }, .act("square.and.arrow.up", t("Share")) { [self] in share(s) }), .line,
            .act(isPinned(pin) ? "pin.slash" : "pin", t(isPinned(pin) ? "Unpin" : "Pin")) { [self] in togglePin(pin, s) }, .more("text.badge.plus", t("Add to playlist")) { [self] in choices([s]) }, .line,
            .act("text.line.first.and.arrowtriangle.forward", t("Play next")) { deck.queue([s], next: true) }, .act("text.line.last.and.arrowtriangle.forward", t("Add to queue")) { deck.queue([s], next: false) },
            .act("dot.radiowaves.left.and.right", t("Start radio")) { deck.radio(s) }, .line]
        if !s.album.isEmpty, s.album != "YouTube" { out.append(.act("square.stack", t("Go to album"), about: s.album) { [self] in openAlbum(s) }) }
        if who.count > 1 { out.append(.more("music.microphone", t("Go to artist"), about: who.map(\.name).joined(separator: ", ")) { [self] in who.map { a in .act("music.microphone", a.name) { [self] in open(a) } } }) }
        else if let a = who.first { out.append(.act("music.microphone", t("Go to artist"), about: a.name) { [self] in open(a) }) }
        out += [.act("info.circle", t("View credits")) { [self] in sheet = .credits(s) }, .act("quote.bubble", t("Share lyrics")) { [self] in shareLyrics(s) }, .line]
        if s.localPath == nil { out += loads.items([s], nil) + [.act("questionmark.circle", t("Wrong song?")) { [self] in findOthers(s) }] }
        if let by = Ai.says(s) { out.append(.act("tag.slash", t("Remove the AI tag"), about: t(by.why)) { [self] in notAi(s) }) }
        out += not(Not.about(s))
        if let inPlaylist { out += [.line, .act("minus.circle", t("Remove from this playlist"), red: true) { [self] in remove(from: inPlaylist, s) }] }
        return out
    }

    func choices(_ songs: [Track]) -> [Entry] {
        [.act("plus", t("New playlist")) { [self] in edit(nil, songs) }] + (playlists.isEmpty ? [] : [.line]) + playlists.map { p in .act("music.note.list", p.name) { [self] in add(to: p.id, songs) } }
    }

    private func not(_ all: [Not.Entry]) -> [Entry] {
        if all.isEmpty { return [] }
        return [.more("hand.thumbsdown", t("Not Interested")) { [self] in
            all.map { e in
                let icon: String
                switch e.kind { case .song: icon = "music.note"; case .artist: icon = "music.microphone"; case .album: icon = "square.stack"; case .style: icon = "guitars"; case .tile: icon = "music.note.list" }
                return .act(icon, e.shown) { [self] in notInterested(e) }
            }
        }]
    }

    /// For a whole list: a playlist, an album, a mix.
    private func list(_ songs: [Track], _ name: String?) -> [Entry] {
        [.more("text.badge.plus", t("Add to playlist")) { [self] in choices(songs) }, .line, .act("text.line.first.and.arrowtriangle.forward", t("Play next")) { deck.queue(songs, next: true) },
            .act("text.line.last.and.arrowtriangle.forward", t("Add to queue")) { deck.queue(songs, next: false) }, .act("shuffle", t("Add to queue, shuffled")) { deck.queue(songs.shuffled(), next: false) }, .line] + loads.items(songs, name)
    }

    static let SORTS = ["As it is", "Title", "Artist", "Album", "Length", "Newest first"]

    /// The menu of an open page.
    func menu(_ o: Open) -> [Entry] {
        guard let page = o.page else { return [] }
        let link = page.kept.flatMap { c in page.isArtist ? c.id.hasPrefix("UC") ? "https://music.youtube.com/channel/\(c.id)" : nil : Links.address(c) }
        let kept = isKept(page.kept?.id), key = key(of: o.place, page)
        var out: [Entry] = []
        let a: Entry? = page.isArtist ? { let on = news.follows(page.kept?.id); return .act(on ? "bell.fill" : "bell", t(on ? "Following" : "Follow"), on: on) { news.toggle(o) } }()
            : page.kept != nil ? .act(kept ? "checkmark" : "plus", t(kept ? "In your library" : "Add to Library"), on: kept) { [self] in toggleKept(o) } : nil
        let b: Entry? = link.map { l in .act("square.and.arrow.up", t("Share")) { [self] in share(page.title, l) } }
        if let a, let b { out += [.pair(a, b), .line] } else if let c = a ?? b { out += [c, .line] }
        if let key { out.append(.act(isPinned(key) ? "pin.slash" : "pin", t(isPinned(key) ? "Unpin" : "Pin")) { [self] in togglePin(key) }) }
        if !o.songs.isEmpty { out += list(o.songs, page.title) }
        if o.songs.count > 1, !page.isArtist {
            out.append(.more("arrow.up.arrow.down", t("Sort by"), about: t(Yield.SORTS[o.sort])) { Yield.SORTS.enumerated().map { i, n in .act(i == o.sort ? o.down ? "chevron.up" : "checkmark" : "", t(n)) { if o.sort == i { o.down.toggle() } else { o.sort = i; o.down = false } } } })
        }
        if !o.songs.isEmpty, !page.isArtist { out.append(.act("plus.square.on.square", t("Copy to a new playlist")) { [self] in edit(nil, o.songs, name: page.title) }) }
        if o.songs.contains(where: { $0.localPath == nil && ($0.spotifyId != nil || $0.youtubeId == nil) }) { out.append(.act("questionmark.circle", t("Check for wrong songs")) { [self] in check(page.title, o.songs, quietly: false) }) }
        if case .mine(let id) = o.place { out += [.line, .act("pencil", t("Edit")) { [self] in edit(id) }, .sure("trash", t("Delete"), asks: t("Delete this playlist?")) { [self] in deletePlaylist(id) }] }
        if case .kept(let id) = o.place { out += [.line, .sure("trash", t("Remove from Library"), asks: t("Remove it from your library?")) { [self] in unkeep(id); back() }] }
        return out
    }
    private func key(of p: Place, _ page: Page) -> String? {
        switch p {
        case .liked: return "liked"
        case .mine(let id): return "user:\(id)"
        case .kept(let id): return "saved:\(id)"
        case .album, .playlist, .at: return page.kept.flatMap { isKept($0.id) ? "saved:\($0.id)" : nil }
        default: return nil
        }
    }

    func menu(_ i: LibItem) -> [Entry] {
        if let s = i.song { return menu(s) }
        let songs = songs(of: i.place) ?? []
        var out: [Entry] = songs.isEmpty ? [] : [.act("play", t("Play")) { deck.all(songs, shuffled: false) }, .act("shuffle", t("Shuffle play")) { deck.all(songs, shuffled: true) }, .line]
        out.append(.act(isPinned(i.key) ? "pin.slash" : "pin", t(isPinned(i.key) ? "Unpin" : "Pin")) { [self] in togglePin(i.key) })
        if !songs.isEmpty { out += list(songs, i.title) }
        if case .mine(let id)? = i.place { out += [.line, .act("pencil", t("Edit")) { [self] in edit(id) }, .sure("trash", t("Delete"), asks: t("Delete this playlist?")) { [self] in deletePlaylist(id) }] }
        if case .kept(let id)? = i.place {
            out.append(.line)
            if let l = set.collections.first(where: { $0.id == id }).flatMap(Links.address) { out.append(.act("square.and.arrow.up", t("Share")) { [self] in share(i.title, l) }) }
            out.append(.sure("trash", t("Remove from Library"), asks: t("Remove it from your library?")) { [self] in unkeep(id) })
        }
        return out
    }

    func menu(_ i: Tile) -> [Entry] {
        if i.kind == .track, let s = i.song { return menu(s) }
        var out: [Entry] = []
        if i.kind == .mix {
            out = [.act("play", t("Play")) { deck.list(i.tracks, 0) }, .act("shuffle", t("Shuffle play")) { deck.all(i.tracks, shuffled: true) }, .line] + list(i.tracks, i.title) + [.line]
        } else if i.kind != .category {
            func fetched(_ icon: String, _ text: String, _ then: @escaping @MainActor (Page) -> Void) -> Entry {
                .act(icon, t(text)) { [self] in
                    let n = working(tf("Loading “{0}”", i.title))
                    work({ try await Yield.page(of: i) }) { [self] r in drop(n); switch r { case .success(let p): then(p); case .failure(let e): fail(tf("Couldn't load “{0}”", i.title), e) } }
                }
            }
            out = [fetched("play", "Play") { deck.list($0.songs, 0) }, fetched("shuffle", "Shuffle play") { deck.all($0.songs, shuffled: true) }, .line, fetched("text.line.first.and.arrowtriangle.forward", "Play next") { deck.queue($0.songs, next: true) },
                fetched("text.line.last.and.arrowtriangle.forward", "Add to queue") { deck.queue($0.songs, next: false) }, fetched("arrow.down.circle", "Download") { loads.add($0.songs, $0.title) }]
            if let id = i.id {
                let link: String? = switch i.kind {
                case .album: "https://music.youtube.com/browse/\(id)"
                case .playlist: "https://music.youtube.com/playlist?list=\(id.without(prefix: "VL"))"
                case .artist: id.hasPrefix("UC") ? "https://music.youtube.com/channel/\(id)" : nil
                case .spotAlbum: "https://open.spotify.com/album/\(id)"
                default: nil
                }
                if let link { out.append(.act("square.and.arrow.up", t("Share")) { [self] in share(i.title, link) }) }
            }
            out.append(.line)
        }
        if let id = i.id, news.found.contains(where: { $0.id == id }) { out.append(.act("eye.slash", t("Ignore")) { news.ignore(id) }) }
        return out + not(Not.about(i))
    }

    nonisolated private static func page(of i: Tile) async throws -> Page {
        let id = i.id ?? ""
        switch i.kind {
        case .album: return try await Ytm.album(id)
        case .spotAlbum: return try await Links.open(.spotify(kind: "album", id: id))
        case .named: guard let a = await Ytm.findAlbum(i.title, i.by.before(","))?.id else { throw other("YouTube Music doesn't have it") }; return try await Ytm.album(a)
        case .spotArtist: guard let a = try await Ytm.theArtist(i.title)?.id else { throw other("YouTube Music doesn't have them") }; return try await Ytm.artist(a)
        case .artist: return try await Ytm.artist(id)
        default: return try await Ytm.playlist(id, 1000)
        }
    }
    /// Plays a tile's songs without opening it.
    func play(_ i: Tile) {
        if !i.tracks.isEmpty { return deck.list(i.tracks, 0) }
        let n = working(tf("Loading “{0}”", i.title))
        work({ try await Yield.page(of: i) }) { [self] r in drop(n); switch r { case .success(let p): deck.list(p.songs, 0); case .failure(let e): fail(tf("Couldn't load “{0}”", i.title), e) } }
    }

    // MARK: - the phone around it

    /// What's on top of everything on the screen: that's where the phone's own sheets go.
    static var front: UIViewController? {
        let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }
        var c = w?.rootViewController
        while let p = c?.presentedViewController, !p.isBeingDismissed { c = p }
        return c
    }
    func share(_ title: String, _ link: String) { shareAll([URL(string: link) ?? link]) }
    func shareAll(_ what: [Any]) {
        let a = UIActivityViewController(activityItems: what, applicationActivities: nil)
        guard let f = Yield.front else { return }
        a.popoverPresentationController?.sourceView = f.view
        f.present(a, animated: true)
    }
    func share(_ s: Track) { work({ if s.spotifyId == nil, s.localPath == nil { _ = try? await Yt.videoId(s) }; return Links.address(s) }) { [self] r in share(s.title, (try? r.get()) ?? Links.address(s)) } }
    private func shareLyrics(_ s: Track) {
        let n = working(t("Looking for lyrics…"))
        work({ () -> [Lyrics] in if let k = LyricsFinder.kept(s) { return k }; return try await LyricsFinder.fetch(s, s.duration, Yt.known(s)) }) { [self] r in
            drop(n)
            let lines = ((try? r.get())?.first?.lines ?? []).filter { !$0.text.isBlank }
            if lines.isEmpty { tell(t("No lyrics")) } else { shareAll([lines.map(\.text).joined(separator: "\n") + "\n\n\(s.title) – \(s.artist)"]) }
        }
    }
    func copy(_ text: String) { UIPasteboard.general.string = text; tell(t("Link copied")) }
    func browse(_ url: String) { if let u = URL(string: url) { UIApplication.shared.open(u) } }
}
