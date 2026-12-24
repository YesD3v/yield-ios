// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// Songs downloaded to play without the internet: the Offline folder and its list.
enum Offline {
    /// `also`: a song that's here under another name already, the one a second service has for it. It isn't listed twice, and goes with the first.
    private struct Entry { var file: String; var track: Track; var also = false }
    private static let list = Guarded<[String: Entry]>([:])
    private static var dir: URL { Store.data.appendingPathComponent("Offline") }

    static func open() {
        let all = Store.load("downloads.json").map.map { ($0.key, Entry(file: $0.value["file"].str ?? "", track: Track($0.value["track"]), also: $0.value["also"].bool ?? false)) }
        list.value = Dictionary(all, uniquingKeysWith: { $1 })
    }

    static func has(_ key: String) -> Bool { list.with { $0[key] != nil } }
    static var count: Int { list.with { $0.values.filter { !$0.also }.count } }
    /// The song's file, if it's downloaded.
    static func find(_ key: String) -> URL? {
        guard let f = list.with({ $0[key]?.file }) else { return nil }
        let u = dir.appendingPathComponent(f)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
    /// The newest first.
    static func songs() -> [Track] {
        list.value.values.filter { !$0.also }.map { ((try? dir.appendingPathComponent($0.file).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast, $0.track) }
            .sorted { ($1.0, $0.1.title) < ($0.0, $1.1.title) }.map(\.1)
    }
    static func size() -> Int { folderSize(dir) }

    /// Downloads a song and keeps it (until it's all in, or it's called off).
    static func download(_ t: Track, stop: @escaping () -> Bool, part: @escaping (Double) -> Void) async throws {
        if t.localPath != nil || has(t.key) { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let from: URL, name: String
        switch try await Yt.audio(t) {
        case .whole(let u): from = u; name = u.lastPathComponent // it's in the cache already: just a copy
        case .coming(let s):
            while !s.complete {
                if stop() || Task.isCancelled { throw Trouble.stopped }
                if let e = s.failed { throw e }
                part(Double(s.available) / Double(s.length))
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            name = "\(s.id).\(s.ext)"
            guard let u = FileManager.default.fileExists(atPath: s.file.path) ? s.file : Cache.find(s.id) else { throw other("it was gone before it was kept") }
            from = u
        }
        let to = dir.appendingPathComponent(name), half = dir.appendingPathComponent("\(name).part")
        try? FileManager.default.removeItem(at: half)
        do {
            try FileManager.default.copyItem(at: from, to: half)
            try? FileManager.default.removeItem(at: to)
            try FileManager.default.moveItem(at: half, to: to)
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: to.path)
        } catch { throw (error as NSError).code == NSFileWriteOutOfSpaceError ? Trouble.noRoom : other("couldn't save it") }
        // (It can always be downloaded again: it stays out of the phone's backup.)
        var u = to, v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
        list.with { $0[t.key] = Entry(file: name, track: t) }
        save()
    }

    /// The same songs under other names: what's downloaded of them goes by the new ones. Where `used` still knows the old one too, it goes by both.
    @discardableResult static func follow(_ was: [Track], _ now: [Track], used: (String) -> Bool) -> Bool {
        let had = was.filter { has($0.key) }
        if had.isEmpty { return false }
        struct Who: Hashable { let title: String, by: String; init(_ t: Track) { title = squash(cleanTitle(t.title)); by = squash(names(t.artist).first ?? "") } }
        let by = Dictionary(had.map { (Who($0), $0) }, uniquingKeysWith: { $1 })
        var gone = Set<String>(), any = false
        list.with { l in
            for t in now where l[t.key] == nil {
                guard let old = by[Who(t)], let k = l[old.key] else { continue }
                let stays = gone.contains(old.key) || used(old.key)
                l[t.key] = Entry(file: k.file, track: t, also: k.also || stays)
                if !stays { gone.insert(old.key) }
                any = true
            }
            for k in gone { l[k] = nil }
        }
        if any { save() }
        return any
    }

    static func remove(_ key: String) {
        let file = list.with { l -> String? in
            guard let k = l.removeValue(forKey: key) else { return nil }
            if !k.also { for (n, o) in l where o.also && o.file == k.file { l[n] = nil } }
            // Two songs can share one upload.
            return l.values.contains { $0.file == k.file } ? nil : k.file
        }
        if let file { try? FileManager.default.removeItem(at: dir.appendingPathComponent(file)) }
        save()
    }

    private static func save() {
        Store.save("downloads.json") {
            let all = list.value
            return .object(.init(all.map(\.key), all.map { let j = obj(["file": $0.value.file, "track": $0.value.track]); return $0.value.also ? j.with(obj(["also": true])) : j }))
        }
    }

    /// Puts a file in as if it had been downloaded (a demo library, or a test).
    static func put(_ t: Track, _ file: String) { list.with { $0[t.key] = Entry(file: file, track: t) }; save() }
}

/// Songs streamed lately, kept on disk up to a size, so they start at once the next time.
enum Cache {
    private static var dir: URL { Store.local.appendingPathComponent("songs") }
    static var limit: Int64 = 0 { didSet { trim(nil) } }
    /// Which song each of them is: the files themselves don't say.
    private static let names = Guarded<[String: Track]>(Dictionary(Store.load("cached-songs.json").map.map { ($0.key, Track($0.value)) }, uniquingKeysWith: { $1 }))

    static func find(_ video: String) -> URL? {
        for e in ["webm", "m4a"] {
            let u = dir.appendingPathComponent("\(video).\(e)")
            if FileManager.default.fileExists(atPath: u.path) { try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: u.path); return u }
        }
        return nil
    }
    static func has(_ video: String) -> Bool { ["webm", "m4a"].contains { FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(video).\($0)").path) } }
    static func size() -> Int { folderSize(dir) }

    static func remember(_ video: String, _ t: Track) {
        let new = names.with { n -> Bool in if n[video]?.key == t.key { return false }; n[video] = t; return true }
        guard new else { return }
        if names.with({ $0.count }) > 3000 { for k in names.value.keys where !has(k) { names.with { $0[k] = nil } } }
        Store.save("cached-songs.json") { names.value.json }
    }

    private struct File { let url: URL, at: Date, size: Int64 }
    private static func files() -> [File] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])) ?? []).compactMap { u in
            let v = try? u.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            return File(url: u, at: v?.contentModificationDate ?? .distantPast, size: Int64(v?.fileSize ?? 0))
        }.sorted { $0.at < $1.at }
    }
    /// Every song that's kept whole, the one heard last first.
    static func songs() -> [Track] { files().reversed().compactMap { f in names.with { $0[f.url.deletingPathExtension().lastPathComponent] } } }

    static func keep(_ s: SongFile) {
        if limit < s.length { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let to = dir.appendingPathComponent("\(s.id).\(s.ext)"), half = to.appendingPathExtension("part")
        if FileManager.default.fileExists(atPath: to.path) { return }
        try? FileManager.default.removeItem(at: half)
        do { try FileManager.default.copyItem(at: s.file, to: half); try FileManager.default.moveItem(at: half, to: to) } catch { try? FileManager.default.removeItem(at: half) }
        trim(s.id)
    }

    private static func trim(_ not: String?) {
        let all = files()
        var size = all.reduce(0) { $0 + $1.size }
        for f in all {
            if size <= limit { break }
            if f.url.deletingPathExtension().lastPathComponent == not { continue }
            size -= f.size
            try? FileManager.default.removeItem(at: f.url)
        }
    }
    static func clear() { try? FileManager.default.removeItem(at: dir) }
}

/// Music files of your own. They live in Yield's folder in the Files app, or came in from there.
enum Local {
    /// Where the Files app shows Yield's folder.
    static var folder = URL(fileURLWithPath: NSTemporaryDirectory())
    static let KINDS: Set<String> = ["mp3", "m4a", "aac", "flac", "wav", "aif", "aiff", "caf", "alac", "opus", "webm"]

    /// A path as it's kept: from the folder on, because the app's own place changes with every update.
    static func kept(_ u: URL) -> String { let base = folder.standardizedFileURL.path, p = u.standardizedFileURL.path; return p.hasPrefix(base + "/") ? "own/" + p.dropFirst(base.count + 1) : p }
    static func file(_ path: String) -> URL {
        if path.hasPrefix("own/") { return folder.appendingPathComponent(String(path.dropFirst(4))) }
        if path.hasPrefix("data/") { return Store.data.appendingPathComponent(String(path.dropFirst(5))) }
        return URL(fileURLWithPath: path.without(prefix: "file://"))
    }
    /// Every music file in there, the newest first.
    static func files() -> [URL] {
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) else { return [] }
        return all.compactMap { $0 as? URL }.filter { KINDS.contains($0.pathExtension.lowercased()) }
            .map { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast, $0) }.sorted { $0.0 > $1.0 }.map(\.1)
    }
}
