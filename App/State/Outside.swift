// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import UIKit
import WidgetKit

/// Tells the widget what's playing, and does what its buttons ask for.
@MainActor let outside = Outside()
@MainActor final class Outside {
    private var last = Now()
    private var asked = ""

    func open() {
        Hand.does = { act in await outside.does(act) }
        Store.log("widget: \(Now.folder == nil ? "there's no folder to share with it" : "ready")")
    }

    /// Called whenever something about the playing song changes; the widget only hears about what it shows.
    func show() {
        guard Now.folder != nil, app.ready || deck.current != nil else { return }
        var n = Now()
        n.nothing = t("Nothing is playing")
        if let s = deck.current {
            n.title = s.title; n.artist = s.artist; n.length = deck.length; n.position = deck.position; n.speed = deck.soundNow.speed
            n.playing = deck.playing
            if let m = app.mood { n.top = hex(m.a); n.bottom = hex(m.b) }
            if let url = app.coverOf(s) { n.cover = cover(url) }
        }
        let same = n.title == last.title && n.artist == last.artist && n.playing == last.playing && n.length == last.length && n.speed == last.speed && n.cover == last.cover && n.top == last.top && n.bottom == last.bottom && n.nothing == last.nothing
        // (Where the song is only matters when it isn't where the widget thinks it is.)
        if same, abs(n.position - last.position(n.at)) < 1.2 { return }
        last = n
        n.write()
        WidgetCenter.shared.reloadTimelines(ofKind: Now.kind)
    }

    private func hex(_ c: RGB) -> UInt32 { func b(_ v: Float) -> UInt32 { UInt32((v.clamped(0, 1) * 255).rounded()) }; let r = b(c.r) << 16, g = b(c.g) << 8; return r | g | b(c.b) }

    /// The cover's file in the shared folder. If it isn't there yet it's put there, and the widget hears about it then.
    private func cover(_ url: String) -> String {
        guard let folder = Now.folder else { return "" }
        let name = "cover-\(shortName(url)).jpg", to = folder.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: to.path) { return name }
        if asked != url {
            asked = url
            Task {
                guard let d = await Pictures.shared.get(url, 544)?.jpegData(compressionQuality: 0.86) else { asked = ""; return }
                // Only the newest is kept.
                for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent.hasPrefix("cover-") { try? FileManager.default.removeItem(at: f) }
                try? d.write(to: to, options: .atomic)
                asked = ""
                show()
            }
        }
        return last.title == deck.current?.title ? last.cover : ""
    }

    private func does(_ act: Hand.Act) async {
        // Started only for this, Yield has to read what was playing first.
        for _ in 0..<120 { if deck.current != nil || app.ready { break }; try? await Task.sleep(for: .milliseconds(50)) }
        guard deck.current != nil else { return }
        let was = deck.playing || deck.busy
        switch act { case .toggle: deck.toggle(); case .next: deck.skip(byHand: true); case .back: deck.previous() }
        // The phone lets Yield go on in the background once there's sound: until then this isn't over.
        if act != .toggle || !was { for _ in 0..<200 { if deck.playing { break }; try? await Task.sleep(for: .milliseconds(50)) } }
        try? await Task.sleep(for: .milliseconds(120))
        show()
    }
}
