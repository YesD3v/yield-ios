// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import AVFoundation
import Foundation

/// Songs of your own: music files in Yield's folder in the Files app.
enum OwnMusic {
    /// Every one of them, the newest first. What's in a file is read once.
    static func scan() async -> [Track] {
        let was = Dictionary(Store.load("own-music.json").map.map { ($0.key, $0.value) }, uniquingKeysWith: { $1 })
        var now: [(String, Json)] = [], out: [Track] = [], whole: [String: String] = [:]
        func keep(_ path: String, _ k: Json) { now.append((path, k)); out.append(Track(k["track"])); if let kind = k["kind"].str, !kind.isEmpty { whole[path] = kind } }
        for u in Local.files() {
            let v = try? u.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]), path = Local.kept(u)
            let stamp = "\(v?.fileSize ?? 0) \(Int(v?.contentModificationDate?.timeIntervalSince1970 ?? 0))"
            if let k = was[path], k["stamp"].str == stamp, k["kind"].str != nil { keep(path, k); continue }
            keep(path, obj(["stamp": stamp, "track": await read(u, path), "kind": await kind(u)]))
        }
        Local.know(out, whole)
        let all = now
        if all.count != was.count || all.contains(where: { was[$0.0]?["kind"].str == nil }) { Store.save("own-music.json") { .object(.init(all.map(\.0), all.map(\.1))) } }
        return out
    }

    /// What kind of lossless file it is ("" when it isn't one). Whether an M4A is one only shows inside.
    private static func kind(_ u: URL) async -> String {
        switch u.pathExtension.lowercased() {
        case "flac": return "FLAC"
        case "wav": return "WAV"
        case "aif", "aiff": return "AIFF"
        case "alac": return "ALAC"
        case "m4a", "caf":
            guard let all = try? await AVURLAsset(url: u).loadTracks(withMediaType: .audio), let f = try? await all.first?.load(.formatDescriptions).first else { return "" }
            return CMFormatDescriptionGetMediaSubType(f) == kAudioFormatAppleLossless ? "ALAC" : ""
        default: return ""
        }
    }

    private static func read(_ u: URL, _ path: String) async -> Track {
        let a = AVURLAsset(url: u), tags = (try? await a.load(.commonMetadata)) ?? []
        func text(_ k: AVMetadataIdentifier) async -> String? { guard let i = AVMetadataItem.metadataItems(from: tags, filteredByIdentifier: k).first else { return nil }; return (try? await i.load(.stringValue))?.trimmed.some }
        var title = await text(.commonIdentifierTitle), artist = await text(.commonIdentifierArtist)
        let album = await text(.commonIdentifierAlbumName)
        // "Artist - Title.mp3"
        let name = u.deletingPathExtension().lastPathComponent
        if title == nil, artist == nil, name.contains(" - ") { artist = name.before(" - ").trimmed; title = name.after(" - ").trimmed }
        var seconds = (try? await a.load(.duration))?.seconds ?? 0
        if !seconds.isFinite || seconds <= 0 { seconds = (try? Unpack.open(.whole(u)))?.seconds ?? 0 }
        var image: String?
        if let i = AVMetadataItem.metadataItems(from: tags, filteredByIdentifier: .commonIdentifierArtwork).first, let d = (try? await i.load(.dataValue)) ?? nil, d.count > 100 {
            let file = "art/\(shortName("\(artist ?? "")|\(album ?? path)")).jpg", to = Store.data.appendingPathComponent(file)
            try? FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: to.path) { try? d.write(to: to, options: .atomic) }
            image = "data/\(file)"
        }
        return Track(title: title ?? name, artist: artist ?? "", album: album ?? "", duration: seconds, image: image, localPath: path)
    }

    /// Copies files that were picked into Yield's folder; how many made it.
    static func take(_ files: [URL]) async -> Int {
        var n = 0
        for u in files {
            let mine = u.startAccessingSecurityScopedResource()
            defer { if mine { u.stopAccessingSecurityScopedResource() } }
            var to = Local.folder.appendingPathComponent(u.lastPathComponent)
            if FileManager.default.fileExists(atPath: to.path) {
                // The very same file is here already, or another one of that name.
                if (try? FileManager.default.attributesOfItem(atPath: to.path)[.size] as? Int) == (try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int) { n += 1; continue }
                to = Local.folder.appendingPathComponent("\(u.deletingPathExtension().lastPathComponent) \(Int.random(in: 2...999)).\(u.pathExtension)")
            }
            if (try? FileManager.default.copyItem(at: u, to: to)) != nil { n += 1 }
        }
        return n
    }
}
