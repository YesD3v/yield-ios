// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Observation
import UIKit

/// Updates. Yield looks for a newer release on GitHub when it opens and every few hours, says what's new in it, and leads to it. An iPhone
/// doesn't let an app put in its own update: that's done the way Yield came onto it.
@MainActor let updates = Updates()
@MainActor @Observable final class Updates {
    @ObservationIgnored private let list = "https://api.github.com/repos/YesD3v/yield-ios/releases?per_page=20"
    @ObservationIgnored private let files = "https://github.com/YesD3v/yield-ios/releases/download/"
    static let mine = Bundle.main.object(forInfoDictionaryKey: "YieldVersion") as? String ?? "0"

    /// The newer version, if there's one that wasn't skipped.
    private(set) var new: Version?
    private(set) var looking = false
    private var words = ""
    /// What Settings says about it.
    var status: String { words.some ?? t("Looks for a newer version when it opens, and every few hours") }
    @ObservationIgnored private var looked: Date?

    func open() { app.later(3) { [self] in look(asked: false) } }
    /// Every now and then while Yield is open.
    func watch() { if let looked, Date().timeIntervalSince(looked) > 6 * 3600 { look(asked: false) } }

    func look(asked: Bool) {
        if looking { return }
        if app.cutOff { if asked { app.fail(t("No internet")) }; return }
        looking = true
        looked = Date()
        words = t("Looking for a newer version")
        let (list, files, mine) = (list, files, Updates.mine)
        app.work({ () -> Version? in
            do { return Version.pick(try await Net.json(list, [("User-Agent", "Yield-Updater"), ("Accept", "application/vnd.github+json"), ("X-GitHub-Api-Version", "2022-11-28")]), mine: mine, from: files) } catch Trouble.status(404) { return nil } // (no release yet)
        }) { [self] r in
            looking = false
            switch r {
            case .failure(let e): words = t("Couldn't reach GitHub"); Store.log("update: \(said(e))"); if asked { app.fail(t("Couldn't look for updates"), e) }
            case .success(nil): words = t("You have the newest version"); new = nil; if asked { app.done(words) }
            case .success(let v?):
                if !asked, app.set.skippedUpdate == v.tag { words = tf("{0} is out. You skipped it", v.title); return }
                words = tf("{0} is out", v.title)
                let known = new?.tag == v.tag
                new = v
                if asked { app.sheet = .update } else if !known { app.offer("\(words)  ·  \(t("What's new"))") { app.sheet = .update } }
            }
        }
    }

    func skip() { guard let v = new else { return }; app.change { $0.skippedUpdate = v.tag }; words = tf("{0} is out. You skipped it", v.title); new = nil; app.sheet = nil }

    /// Apps that can put another app onto this phone, and are on it.
    var helpers: [(name: String, link: String)] {
        guard let v = new else { return [] }
        return [("SideStore", "sidestore://install?url="), ("AltStore", "altstore://install?url="), ("LiveContainer", "livecontainer://install?url=")].map { ($0.0, $0.1 + Net.escape(v.file)) }.filter { URL(string: $0.link).map(UIApplication.shared.canOpenURL) == true }
    }
    var line: String { new.map { v in ([Version.ago(v.published).some.map { tf("Released {0}", $0) }, Version.megabytes(v.size), v.behind > 1 ? tf("{0} versions since yours", v.behind) : nil] as [String?]).compactMap { $0 }.joined(separator: "  ·  ") } ?? "" }

    /// For trying out how it looks.
    func pretend() { new = Version(tag: "v2099.1.1", title: "Yield 2099.1.1", tagline: "a pretend update", published: Store.now(), size: 9_105_472, notes: "### Something new\n- **Bold** news, and what it does for you\n- Another one, a little longer, so it goes on in a second line\n\n### Fixed\n- Small things", file: "https://github.com", page: "https://github.com", behind: 2) }
}
