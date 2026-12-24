// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import AppIntents
import Foundation

// What the app and its widget share: what's playing, and what the widget's buttons do.

/// What's playing, as the app wrote it down last.
struct Now: Codable, Equatable {
    var title = "", artist = ""
    var playing = false
    /// Where the song was at that moment, how long it is, and how fast it goes.
    var at = Date(), position = 0.0, length = 0.0, speed = 1.0
    /// Two of the cover's colors (0xRRGGBB), and the cover itself: a file in the shared folder.
    var top: UInt32 = 0x3A3A42, bottom: UInt32 = 0x101014
    var cover = ""
    /// What it says when nothing plays, in the app's language.
    var nothing = "Nothing is playing"

    static let kind = "song"
    /// The folder both can read. Whoever puts Yield on a phone gives it one that's named after the app.
    static let folder: URL? = {
        var id = Bundle.main.bundleIdentifier ?? "com.yesd3v.yield"
        if Bundle.main.bundleURL.pathExtension == "appex", let dot = id.lastIndex(of: ".") { id = String(id[..<dot]) }
        for name in ["group.\(id)"] + groups { if let u = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name) { return u } }
        return nil
    }()
    /// The names of the shared folders this app was given, in case it's called something else: they're in the paper it was signed with.
    private static var groups: [String] {
        guard let u = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let d = try? Data(contentsOf: u) else { return [] }
        let all = String(decoding: d, as: UTF8.self)
        guard let key = all.range(of: "com.apple.security.application-groups"), let end = all.range(of: "</array>", range: key.upperBound..<all.endIndex) else { return [] }
        return all[key.upperBound..<end.lowerBound].components(separatedBy: "<string>").dropFirst().compactMap { $0.components(separatedBy: "</string>").first }
    }

    static func read() -> Now {
        guard let u = folder?.appendingPathComponent("now.json"), let d = try? Data(contentsOf: u), let n = try? JSONDecoder().decode(Now.self, from: d) else { return Now() }
        return n
    }
    func write() {
        guard let u = Now.folder?.appendingPathComponent("now.json"), let d = try? JSONEncoder().encode(self) else { return }
        try? d.write(to: u, options: .atomic)
    }

    /// Where the song is at that time.
    func position(_ then: Date) -> Double { let p = playing ? position + then.timeIntervalSince(at) * speed : position; return min(max(p, 0), max(length, 0)) }
    /// When it began and when it's over, as if it had been played in one go.
    var span: ClosedRange<Date> { let from = at.addingTimeInterval(-position / max(speed, 0.1)); return from...from.addingTimeInterval(max(length, 1) / max(speed, 0.1)) }
}

/// What the buttons do. It's done in the app itself, which the phone starts for it if it isn't running.
@MainActor enum Hand {
    enum Act { case toggle, next, back }
    static var does: (Act) async -> Void = { _ in }
}
struct ToggleSong: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or pause"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { await Hand.does(.toggle); return .result() }
}
struct NextSong: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next song"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { await Hand.does(.next); return .result() }
}
struct SongBefore: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous song"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { await Hand.does(.back); return .result() }
}
