// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// A song's file, filling as it downloads. A reader that gets ahead of the download waits for it.
final class SongFile: @unchecked Sendable {
    let id: String
    let length: Int64
    let ext: String
    let seconds: Double
    let file: URL
    private let disk: FileHandle?
    /// Its own hold on the file, for reading: it can be read as long as there's a SongFile, also when the file has been tidied away.
    let hold: Int32
    private let lock = NSCondition()
    private var filled: Int64 = 0
    private var trouble: Trouble?
    private var closed = false
    var speed = 0.0
    /// When it was asked for.
    let since = Date()

    init(_ id: String, _ length: Int64, _ ext: String, _ seconds: Double) {
        self.id = id
        self.length = length
        self.ext = ext
        self.seconds = seconds > 1 ? seconds : Double(length) / 16000
        file = Yt.incoming.appendingPathComponent("\(id)-\(UInt32.random(in: 0 ... .max)).\(ext)")
        _ = FileManager.default.createFile(atPath: file.path, contents: nil)
        disk = try? FileHandle(forWritingTo: file)
        hold = open(file.path, O_RDONLY)
    }
    deinit { if hold >= 0 { close(hold) } }

    /// All of it, somewhere else.
    func copy(to: URL) throws {
        if (try? FileManager.default.copyItem(at: file, to: to)) != nil { return }
        guard FileManager.default.createFile(atPath: to.path, contents: nil) else { throw Trouble.noRoom }
        let out = try FileHandle(forWritingTo: to)
        defer { try? out.close() }
        var part = [UInt8](repeating: 0, count: 1 << 20), at: Int64 = 0
        while at < length {
            let n = part.withUnsafeMutableBytes { pread(hold, $0.baseAddress, $0.count, off_t(at)) }
            if n <= 0 { throw other("it was gone before it was kept") }
            try out.write(contentsOf: part[0..<n])
            at += Int64(n)
        }
    }

    var available: Int64 { lock.withLock { filled } }
    var failed: Trouble? { lock.withLock { trouble } }
    var complete: Bool { available >= length }
    private var perSecond: Double { Double(length) / seconds }

    func append(_ d: Data) {
        lock.withLock {
            let n = min(Int64(d.count), length - filled)
            guard n > 0, !closed, let disk else { return }
            do { try disk.write(contentsOf: n == d.count ? d : d.prefix(Int(n))); filled += n } catch { if trouble == nil { trouble = .noRoom } }
            lock.broadcast()
        }
    }
    func fail(_ e: Trouble) { lock.withLock { if trouble == nil { trouble = e }; lock.broadcast() } }

    /// Waits until there's something at `at`; how much, or -1 at the end. Blocks: for the thread that decodes.
    func waitFor(_ at: Int64, _ stop: () -> Bool) throws -> Int64 {
        if at >= length { return -1 }
        let since = Date()
        lock.lock(); defer { lock.unlock() }
        while filled <= at {
            if let trouble { throw trouble }
            if stop() || closed { throw Trouble.stopped }
            if Date().timeIntervalSince(since) > 300 { throw Trouble.down("nothing came for five minutes") }
            _ = lock.wait(until: Date().addingTimeInterval(0.05))
        }
        return filled - at
    }

    /// Enough is in to start, and at this speed the rest arrives before the music needs it. A slow connection builds up a lead first.
    func canStart(_ waited: Double) -> Bool {
        let have = Double(available), all = Double(length)
        if have >= all { return true }
        if have < max(32 * 1024, perSecond) { return false }
        return speed > 0 && (all - have) / (speed * 0.8) <= seconds || waited > 6 && have >= perSecond * 5
    }

    /// It's all in and somewhere else: the file it came in with goes. (Whoever still plays it goes on reading it: `hold`.)
    func drop() {
        lock.withLock {
            if !closed { closed = true; try? disk?.close() }
            try? FileManager.default.removeItem(at: file)
            lock.broadcast()
        }
    }
}

/// What a song plays from.
enum Source { case whole(URL), coming(SongFile) }

enum Quality: String { case high, normal, saver }

/// An upload that may be a song.
struct Candidate: Hashable, Sendable {
    let id: String, title: String, artists: String
    let duration: Double
    let explicit: Bool?
    let music: Bool
    let image: String?

    init(_ id: String, _ title: String, _ artists: String, _ duration: Double, _ explicit: Bool?, _ music: Bool, _ image: String?) {
        self.id = id; self.title = title; self.artists = artists; self.duration = duration; self.explicit = explicit; self.music = music; self.image = image
    }
    init(_ t: Track) { self.init(t.youtubeId ?? "", t.title, t.artist, t.duration, t.explicit, true, t.image) }

    func titleFits(_ title: String) -> Bool {
        let want = squash(title)
        if want.isEmpty { return self.title.localizedCaseInsensitiveContains(title) }
        return music ? squash(cleanTitle(self.title)) == want : squash(self.title).contains(want)
    }
    private func artistFits(_ t: Track) -> Bool {
        func plain(_ s: String) -> String { s.lowercased().filter { !$0.isWhitespace } }
        let hay = plain("\(artists) \(title)")
        return t.artist.split(separator: ",").map { plain(String($0)) }.contains { !$0.isEmpty && hay.contains($0) }
    }
    func isSong(_ t: Track, _ title: String) -> Bool { titleFits(title) && artistFits(t) }

    func score(_ rank: Int, _ t: Track, _ title: String) -> Double {
        let said = self.title.lowercased(), who = artists.lowercased(), original = t.title.lowercased()
        var s = Double(rank) * -2
        if titleFits(title) { s += 30 }
        s += artistFits(t) ? 20 : -60
        if who.hasSuffix("- topic") { s += 25 }
        if said.contains("official audio") { s += 5 }
        s -= 25 * Double(Candidate.unwanted.filter { said.contains($0) && !original.contains($0) }.count)
        // Clean versions mute the swearing: only when Spotify's version is clean too.
        if let explicit {
            switch t.explicit { case true: s += explicit ? 40 : -40; case false: s += explicit ? -10 : 0; default: s += explicit ? 10 : 0 }
        }
        if duration > 0, t.duration > 0 {
            let apart = abs(duration - t.duration)
            s -= min(apart, 180) * 0.5
            if apart <= 3 { s += 15 }
        }
        return s
    }

    /// What's doubtful about it, for this song.
    func doubt(_ t: Track) -> String? {
        let said = title.lowercased(), original = t.title.lowercased()
        func whole(_ w: String) -> Bool { said.range(of: "(?<![\\p{L}\\p{N}])\(NSRegularExpression.escapedPattern(for: w))(?![\\p{L}\\p{N}])", options: .regularExpression) != nil }
        if let w = Candidate.unwanted.first(where: { !original.contains($0) && whole($0) }) { return tf("It says “{0}”", w) }
        let apart = duration - t.duration
        if duration > 0, t.duration > 0, abs(apart) > 6 { return tf(apart > 0 ? "{0} seconds longer than it should be" : "{0} seconds shorter than it should be", Int(abs(apart).rounded())) }
        if t.explicit == true, music, explicit == false { return words("It's the clean version") }
        return music ? nil : words("Only a video was found, not the song itself")
    }

    static let unwanted = ["live", "cover", "karaoke", "remix", "sped up", "slowed", "nightcore", "8d", "instrumental", "reaction", "acoustic", "1 hour", "loop", "clean", "radio edit", "censored", "edited version"]
}

/// `t`, where a song is called t already.
func words(_ s: String) -> String { t(s) }
