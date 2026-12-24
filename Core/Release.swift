// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// A newer version of Yield, as GitHub lists it.
struct Version: Hashable, Sendable {
    var tag: String, title: String, tagline: String, published: String
    var size: Int64
    /// Markdown.
    var notes: String
    /// The app's file, and the page about it.
    var file: String, page: String
    /// How many versions newer than this one there are.
    var behind = 1

    // MARK: versions

    private static func numbers(_ v: String) -> [Int] {
        var out: [Int] = []
        for p in v.trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).before(" ").split(whereSeparator: { ".-+".contains($0) }) { guard let n = Int(p) else { break }; out.append(n) }
        return out
    }
    private static func compare(_ a: [Int], _ b: [Int]) -> Int { for i in 0..<max(a.count, b.count) { let d = (a[safe: i] ?? 0) - (b[safe: i] ?? 0); if d != 0 { return d } }; return 0 }
    /// Whether one version comes after another: 2026.12.19.2 after 2026.12.19, which is after 2026.12.9.
    static func newer(_ a: String, than b: String) -> Bool { compare(numbers(a), numbers(b)) > 0 }

    /// "Yield 2026.12.24 — an updater" is a name and what's in it.
    private static func split(_ name: String) -> (String, String) {
        for s in [" — ", " – ", " - ", ": "] { if let r = name.range(of: s), r.lowerBound > name.startIndex { return (String(name[..<r.lowerBound]).trimmed, String(name[r.upperBound...]).trimmed) } }
        return (name.trimmed, "")
    }
    /// Just the "what's new" part of a release's notes: no download instructions or checksums.
    private static func clean(_ body: String) -> String {
        let l = body.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
        let from = (l.firstIndex { $0.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased().hasPrefix("new in") } ?? -1) + 1
        return l.dropFirst(from).filter { !$0.trimmed.lowercased().hasPrefix("sha-256") }.joined(separator: "\n").trimmed
    }

    /// The newest release after this version, with the notes of every one in between. Only ones whose file is where it should be count.
    static func pick(_ releases: Json, mine: String, from: String) -> Version? {
        let found = releases.list.compactMap { r -> Version? in
            if r["draft"].bool == true || r["prerelease"].bool == true { return nil }
            guard let tag = r["tag_name"].str, !numbers(tag).isEmpty, newer(tag, than: mine) else { return nil }
            let files = r["assets"].list.filter { $0["name"].str?.lowercased().hasSuffix(".ipa") == true }
            guard let f = files.first(where: { $0["name"].str?.lowercased() == "yield.ipa" }) ?? files.first, let url = f["browser_download_url"].str, url.hasPrefix(from), let size = f["size"].long, size > 0 else { return nil }
            let (title, tagline) = split(r["name"].str?.some ?? "Yield \(tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV")))")
            return Version(tag: tag, title: title, tagline: tagline, published: r["published_at"].str ?? "", size: size, notes: clean(r["body"].str ?? ""), file: url, page: r["html_url"].str ?? url)
        }.sorted { compare(numbers($0.tag), numbers($1.tag)) > 0 }
        guard var newest = found.first else { return nil }
        // Several versions behind: what's new in each of them.
        newest.behind = found.count
        if found.count > 1 { newest.notes = found.map { "## \($0.title)\($0.tagline.isEmpty ? "" : ": \($0.tagline)")\n\($0.notes)" }.joined(separator: "\n") }
        return newest
    }

    static func megabytes(_ n: Int64) -> String { let m = Double(n) / 1_048_576; return m >= 10 ? "\(Int(m.rounded())) MB" : String(format: "%.1f MB", m) }
    static func ago(_ iso: String) -> String {
        guard let d = Store.date(iso) else { return "" }
        let h = Int(Date().timeIntervalSince(d) / 3600)
        return h < 1 ? t("just now") : h < 24 ? tf("{0} h ago", h) : h < 48 ? t("yesterday") : tf("{0} days ago", h / 24)
    }
}

/// A library from another Yield: the files it keeps, which are the same everywhere.
struct Library: Sendable {
    var liked: [Track] = [], playlists: [Playlist] = [], kept: [Kept] = [], imported: [String: [Track]] = [:], heard: [Listen] = [], artists: [Followed] = []
    var isEmpty: Bool { liked.isEmpty && playlists.isEmpty && kept.isEmpty && heard.isEmpty && artists.isEmpty }
    static let FILES = ["liked.json", "playlists.json", "settings.json", "library-tracks.json", "listening.json", "releases.json"]

    /// From these files, or from the folders they're in.
    static func read(_ files: [URL]) -> Library {
        var all: [URL] = []
        for u in files { if (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { all += FILES.map { u.appendingPathComponent($0) } } else { all.append(u) } }
        var l = Library()
        for u in all {
            guard let d = try? Data(contentsOf: u), let j = try? Json.parse(d) else { continue }
            switch u.lastPathComponent {
            case "liked.json": l.liked = Track.list(j)
            case "playlists.json": l.playlists = j.list.map { Playlist($0) }
            case "settings.json": l.kept = j["SavedCollections"].list.map { Kept($0) }
            case "library-tracks.json": l.imported = Dictionary(j.map.map { ($0.key, Track.list($0.value)) }, uniquingKeysWith: { $1 })
            case "listening.json": l.heard = j.list.map { Listen($0) }
            case "releases.json": l.artists = j["Artists"].list.map(Followed.read)
            default: break
            }
        }
        // (Songs that are files on that computer aren't on this phone.)
        l.liked.removeAll { $0.localPath != nil }
        for i in l.playlists.indices { l.playlists[i].tracks.removeAll { $0.localPath != nil } }
        return l
    }
}
