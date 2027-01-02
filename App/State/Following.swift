// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation
import Observation

/// Following artists: their pages on YouTube Music are looked at now and then, and what wasn't there before is news.
@MainActor let news = Following()
@MainActor @Observable final class Following {
    private(set) var artists: [Followed] = []
    /// What came out lately, the latest first.
    private(set) var found: [News] = []
    private(set) var busy = false
    @ObservationIgnored private var checked = ""

    func open() {
        let j = Store.load("releases.json")
        artists = j["Artists"].list.map(Followed.read)
        found = j["Found"].list.map(News.read)
        checked = j["CheckedUtc"].str ?? ""
    }
    private func save() { let a = artists, f = found, c = checked; Store.save("releases.json") { obj(["Artists": Json.array(a.map(\.json)), "Found": Json.array(f.map(\.json)), "CheckedUtc": c]) } }

    func follows(_ id: String?) -> Bool { artists.contains { $0.id == id && $0.chosen } }

    /// The bell on an artist's page.
    func toggle(_ o: Open) {
        guard let page = o.page, page.isArtist, let id = page.kept?.id else { return }
        if follows(id) {
            artists.removeAll { $0.id == id }
            app.tell(tf("You won’t hear about {0}’s new music any more", page.title))
        } else {
            var a = artists.first { $0.id == id } ?? Followed(id: id, name: page.title, image: page.image, chosen: true)
            a.chosen = true
            // What's out already is remembered right away: the next thing is new.
            artists = [News.compare(a, page.shelves, Store.now()).0] + artists.filter { $0.id != id }
            app.change { $0.newMusic = true }
            app.done(tf("You’ll hear when {0} has something new", page.title))
        }
        save()
    }
    func bring(_ new: [Followed]) { artists += new.filter { n in !artists.contains { $0.id == n.id } }; save() }
    func put(_ all: [Followed]) { artists = all; save() }
    func unfollow(_ id: String) { artists.removeAll { $0.id == id }; save() }

    /// Every few hours.
    func watch() { if app.set.newMusic, !app.cutOff, Store.daysSince(checked) > 8.0 / 24 { check(asked: false) } }

    func check(asked: Bool) {
        if busy { return }
        busy = true
        let was = artists, heard = app.heard, played = app.set.newMusicFrom == "played"
        app.work({ () -> ([Followed], [News], Bool) in
            var all = was
            if played {
                // The artists you've played most in the last two months are watched as well, if that's wanted.
                var count: [String: Int] = [:]
                for l in heard where l.fraction > 0.4 && Store.daysSince(l.at) < 60 { if let a = Not.split(l.artist).first { count[a, default: 0] += 1 } }
                let names = count.filter { $0.value >= 4 }.sorted { $0.value > $1.value }.prefix(12).map(\.key)
                all = all.filter { a in a.chosen || names.contains { $0.lowercased() == a.name.lowercased() } }
                for n in names where !all.contains(where: { $0.name.lowercased() == n.lowercased() }) && Yt.mayLookAside() { if let f = await Ytm.findArtist(n), f.title.lowercased() == n.lowercased(), let id = f.id { all.append(Followed(id: id, name: f.title, image: f.image, chosen: false)) } }
            } else { all = all.filter(\.chosen) }
            var fresh: [News] = [], failed = 0, now: [Followed] = []
            for a in all.sorted(by: { $0.checked < $1.checked }) {
                if failed >= 3 { now.append(a); continue }
                do {
                    let (n, f) = News.compare(a, try await Ytm.releases(a.id), Store.now())
                    now.append(n); fresh += f; failed = 0
                    try? await Task.sleep(for: .milliseconds(400))
                } catch { failed += 1; now.append(a) }
            }
            return (now, fresh, failed >= 3)
        }) { [self] r in
            busy = false
            guard let (now, fresh, down) = try? r.get() else { return }
            // (Someone may have been followed or let go of in the meantime.)
            artists = now.filter { a in !a.chosen || artists.contains { $0.id == a.id } } + artists.filter { a in a.chosen && !now.contains { $0.id == a.id } }
            found = fresh + found.filter { f in Store.daysSince(f.found) < 120 && !fresh.contains { $0.id == f.id } }
            if !down { checked = Store.now() }
            save()
            if let first = fresh.first {
                let who = fresh.map(\.artist).unique { $0 }
                let line = fresh.count == 1 ? tf("New from {0}: “{1}”", first.artist, first.title) : who.count == 1 ? tf("{0} new releases from {1}", fresh.count, who[0]) : who.count == 2 ? tf("New music from {0} and {1}", who[0], who[1])
                    : tf("New music from {0}, {1} and {2} more", who[0], who[1], who.count - 2)
                app.offer(line) { app.go(fresh.count == 1 ? .album(first.id) : .releases) }
            } else if asked { if artists.isEmpty { app.tell(t("Follow an artist first, with the bell on their page")) } else if down { app.fail(t("Couldn't look for new music")) } else { app.done(t("Nothing new since the last time")) } }
        }
    }

    /// Takes something out of the news. It stays known, so it doesn't come back.
    func ignore(_ id: String) {
        guard let gone = found.first(where: { $0.id == id }) else { return }
        let was = found
        found.removeAll { $0.id == id }
        save()
        app.offer(tf("“{0}” won't be shown here. Tap to undo", gone.title)) { [self] in found = was; save() }
    }

    /// Home's row of what came out in the last month.
    var row: Shelf? { let l = found.filter { Store.daysSince($0.found) < 30 }.map(\.tile); return l.isEmpty ? nil : Shelf(title: "New from artists you follow", subtitle: "As it comes out", items: l) }
}
