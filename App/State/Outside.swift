// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import UIKit
import WidgetKit

/// Tells the widget what's playing, and does what its buttons ask for.
@MainActor let outside = Outside()
@MainActor final class Outside {
    private var last = Now()
    /// The cover that's in the shared folder, with its colors, and the one that's on its way there.
    private var has: (url: String, file: String, top: UInt32, bottom: UInt32)?
    private var asked = ""
    /// (Writing is none of the screen's business.)
    private let desk = DispatchQueue(label: "widget", qos: .utility)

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
            if let url = app.coverOf(s) {
                if has?.url != url { bring(url) }
                // (Until the new one is there, the widget keeps the colors, but not another song's picture.)
                if let has { n.top = has.top; n.bottom = has.bottom; if has.url == url { n.cover = has.file } }
            }
        }
        let same = n.title == last.title && n.artist == last.artist && n.playing == last.playing && n.length == last.length && n.speed == last.speed && n.cover == last.cover && n.top == last.top && n.bottom == last.bottom && n.nothing == last.nothing
        // (Where the song is only matters when it isn't where the widget thinks it is.)
        if same, abs(n.position - last.position(n.at)) < 1.2 { return }
        last = n
        desk.async { n.write(); WidgetCenter.shared.reloadTimelines(ofKind: Now.kind) }
    }

    /// Yield is being closed: the music stops, so the widget says so.
    func close() {
        if !last.playing { return }
        var n = last
        n.position = last.position(.now); n.at = .now; n.playing = false
        desk.sync { n.write() }
        WidgetCenter.shared.reloadTimelines(ofKind: Now.kind)
    }

    nonisolated private static func hex(_ c: RGB) -> UInt32 { func b(_ v: Float) -> UInt32 { UInt32((v.clamped(0, 1) * 255).rounded()) }; let r = b(c.r) << 16, g = b(c.g) << 8; return r | g | b(c.b) }

    /// Puts a cover into the shared folder, and tells the widget once it's there. Only the newest is kept.
    private func bring(_ url: String) {
        guard asked != url, let folder = Now.folder else { return }
        asked = url
        Task {
            let name = "cover-\(shortName(url)).jpg"
            let colors = await Task.detached(priority: .utility) { () -> (UInt32, UInt32)? in
                guard let m = await Pictures.shared.get(url, 544), let d = m.jpegData(compressionQuality: 0.86) else { return nil }
                let mood = await Covers.moodOf(url)
                for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent.hasPrefix("cover-") && f.lastPathComponent != name { try? FileManager.default.removeItem(at: f) }
                guard (try? d.write(to: folder.appendingPathComponent(name), options: .atomic)) != nil else { return nil }
                return (mood.map { Outside.hex($0.a) } ?? 0x3A3A42, mood.map { Outside.hex($0.b) } ?? 0x101014)
            }.value
            if asked == url { asked = "" }
            guard let colors else { return }
            has = (url, name, colors.0, colors.1)
            show()
        }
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
        await withCheckedContinuation { done in desk.async { done.resume() } }
    }
}
