// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation

/// `row`: it begins a row of its own, the next parenthesis of a second voice.
struct Word: Hashable, Sendable {
    var text: String
    var start = 0.0, end = 0.0
    var row = false
    /// Some sources stretch a line's last word over the music that follows.
    var length: Double { min(end - start, 2.5) }
    var json: Json { let j = obj(["text": text, "start": start, "end": end]); return row ? j.with(obj(["row": true])) : j }
}

struct Line: Hashable, Sendable {
    /// nil when the lyrics aren't timed.
    var time: Double?
    var end = 0.0
    var text = ""
    var words: [Word] = []
    /// A second voice, sung in parentheses: smaller, above or under the line.
    var back: [Word] = []
    var backFirst = false
    /// An instrumental break: three dots that fill up.
    var isBreak = false
    /// The source timed every word (not worked out from the line).
    var wordTimed = false

    /// When it lights up: a word-timed line at its first word (its own start can sit in the silence before it).
    var starts: Double? { guard let time, wordTimed, !words.isEmpty else { return time }; return max(time, (words + back).map(\.start).min()! - 0.25) }
    /// When it's done being sung.
    var ends: Double? { isBreak ? nil : wordTimed && !words.isEmpty ? (words + back).map { $0.start + $0.length }.max()! : end }

    var json: Json { obj(["time": time, "end": end, "text": text, "words": Json.array(words.map(\.json)), "back": Json.array(back.map(\.json)), "back_first": backFirst, "is_break": isBreak, "word_timed": wordTimed]) }
    static func pause(_ time: Double, _ end: Double) -> Line { Line(time: time, end: end, isBreak: true) }
}
extension Line {
    init(_ j: Json) {
        func words(_ j: Json) -> [Word] { j.list.map { Word(text: $0["text"].str ?? "", start: $0["start"].num ?? 0, end: $0["end"].num ?? 0, row: $0["row"].bool ?? false) } }
        self.init(time: j["time"].num, end: j["end"].num ?? 0, text: j["text"].str ?? "", words: words(j["words"]), back: words(j["back"]), backFirst: j["back_first"].bool ?? false, isBreak: j["is_break"].bool ?? false, wordTimed: j["word_timed"].bool ?? false)
    }
}

/// `kind`: 0 every word timed, 1 every line, 2 not timed.
struct Lyrics: Hashable, Sendable {
    var from: String
    var kind: Int
    var lines: [Line]
    /// "NetEase" and "NetEase (lines)" are both "netease" in what's saved.
    var source: String { from.hasPrefix("NetEase") ? "netease" : from.hasPrefix("LRCLIB") ? "lrclib" : "youtube" }
}

/// Synced lyrics, matched to the exact length of the audio playing: NetEase times every word, LRCLIB and YouTube Music every line. The best
/// come first; all that was found is kept, so switching is instant.
enum LyricsFinder {
    // MARK: - timing

    private static let LRC = Pattern("^\\[(\\d+):(\\d+(?:\\.\\d+)?)\\](.*)$")
    private static let STAMP = Pattern("<(\\d+):(\\d+(?:\\.\\d+)?)>")
    private static let YRC = Pattern("^\\[(\\d+),(\\d+)\\](.*)$")
    private static let YRC_WORD = Pattern("\\((\\d+),(\\d+),-?\\d+\\)")
    private static let CREDIT = Pattern("(?i)^\\s*(作词|作曲|编曲|制作人|制作|混音|母带|和声|吉他|贝斯|鼓|弦乐|录音|监制|出品|Lyricist|Composer|Producer|Arranger|Written by|Lyrics by|Music by)\\s*[:：]")
    /// What NetEase puts there when a song has no words: "pure music, please enjoy".
    private static let NO_WORDS = Pattern("纯音乐|此歌曲为没有填词|暂无歌词")

    private static func stamp(_ min: String, _ sec: String) -> Double { (Double(min) ?? 0) * 60 + (Double(sec) ?? 0) }
    private static func isMusic(_ s: String) -> Bool { s.unicodeScalars.allSatisfy { $0.properties.isWhitespace || "♪♫♬♩🎵🎶".unicodeScalars.contains($0) } }

    /// Without a time for each word: a line is sung over roughly its length, each word by its share.
    private static func spread(_ text: String, _ start: Double, _ next: Double) -> [Word] {
        let parts = text.words
        let chars = parts.reduce(0.0) { $0 + Double($1.count) + 1 }
        let sung = min((next - start) * 0.95, max(chars * 0.075 + 0.4, 1.2))
        var t = start
        return parts.map { p in let d = sung * Double(p.count + 1) / chars; t += d; return Word(text: "\(p) ", start: t - d, end: t) }
    }

    private static func plain(_ text: String) -> [Line] { text.components(separatedBy: .newlines).map { l in Line(text: l.trimmed, words: l.words.map { Word(text: "\($0) ") }) } }

    private static func pieces(_ body: NSString, _ marks: [(at: NSRange, groups: [String])]) -> [String] {
        marks.indices.map { i in
            let from = marks[i].at.location + marks[i].at.length, to = i + 1 < marks.count ? marks[i + 1].at.location : body.length
            return body.substring(with: NSRange(location: from, length: max(to - from, 0)))
        }
    }

    static func parseLrc(_ lrc: String) -> [Line] {
        struct Raw { let time: Double, text: String, words: [(Double, String)] }
        let raw = lrc.components(separatedBy: .newlines).flatMap { l -> [Raw] in
            // A line that's sung more than once can have all of its times in front: "[00:12.00][01:30.00]Hum it back to me".
            var times: [Double] = [], rest = l.trimmed
            while let m = LRC.first(rest) { times.append(stamp(m[1], m[2])); rest = m[3].trimmed }
            let body = rest as NSString, marks = STAMP.all(body)
            let said = zip(marks, pieces(body, marks)).map { (stamp($0.groups[1], $0.groups[2]), $1) }.filter { !$0.1.isBlank }
            // (Times of single words are only those of the first one.)
            return times.enumerated().map { n, at in Raw(time: at, text: STAMP.replace(rest, "").trimmed, words: n == 0 ? said : []) }
        }.enumerated().sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }.map(\.element)
        var out: [Line] = []
        if let first = raw.first, first.time > 4 { out.append(.pause(0, first.time)) }
        for (i, r) in raw.enumerated() {
            let next = raw[safe: i + 1]?.time ?? (r.time + 6)
            if isMusic(r.text) { out.append(.pause(r.time, next)); continue }
            let words = r.words.isEmpty ? spread(r.text, r.time, next) : r.words.enumerated().map { k, w in Word(text: "\(w.1.trimmed) ", start: w.0, end: r.words[safe: k + 1]?.0 ?? next) }
            out.append(Line(time: r.time, end: next, text: r.text, words: words, wordTimed: !r.words.isEmpty))
        }
        return out
    }

    /// The word data sometimes glues words together ("howto"): its spacing is taken from the line's own text.
    private static func restoreSpaces(_ words: [Word], _ text: String) -> [Word] {
        let all = Array(text)
        var p = 0
        var out: [Word] = []
        for w in words {
            let core = Array(w.text.trimmed)
            while p < all.count, all[p].isWhitespace { p += 1 }
            guard p + core.count <= all.count, String(all[p..<(p + core.count)]).lowercased() == String(core).lowercased() else { return words }
            p += core.count
            var n = w
            n.text = String(core) + (p < all.count && all[p].isWhitespace ? " " : "")
            out.append(n)
        }
        return out
    }

    static func parseYrc(_ yrc: String, _ lrc: String) -> [Line] {
        let reference = parseLrc(lrc)
        func ms(_ s: String) -> Double { (Double(s) ?? 0) / 1000 }
        let timed = yrc.components(separatedBy: .newlines).compactMap { raw -> Line? in
            guard let m = YRC.first(raw.trimmed) else { return nil }
            let start = ms(m[1]), body = m[3] as NSString
            let marks = YRC_WORD.all(body)
            var words = zip(marks, pieces(body, marks)).map { m, text -> Word in let at = ms(m.groups[1]); return Word(text: text, start: at, end: at + ms(m.groups[2])) }.filter { !$0.text.isEmpty }
            if let r = reference.first(where: { !$0.isBreak && $0.time.map { abs($0 - start) < 1.5 } ?? false }) { words = restoreSpaces(words, r.text) }
            // A comma can be held for seconds, which pushes the rest of the line late: it gets no time.
            var shift = 0.0
            words = words.map { w in
                var n = w
                let a = w.start - shift, b = w.end - shift
                n.start = a
                n.end = b
                if !w.text.contains(where: { $0.isLetter || $0.isNumber }), b - a > 0.3 { shift += b - a; n.end = a }
                return n
            }
            let text = words.map(\.text).joined().trimmed
            return text.isEmpty || CREDIT.isIn(text) ? nil : Line(time: start, end: start + ms(m[2]), text: text, words: words, wordTimed: true)
        }
        return withBreaks(timed.sorted { ($0.time ?? 0) < ($1.time ?? 0) })
    }

    private static func withBreaks(_ timed: [Line]) -> [Line] {
        var out: [Line] = []
        var before = 0.0
        for l in timed {
            let t = l.time ?? 0
            if out.isEmpty, t > 4 { out.append(.pause(0, t)) } else if !out.isEmpty, t - before > 5 { out.append(.pause(before + 0.5, t)) }
            before = l.end
            out.append(l)
        }
        return out
    }

    // MARK: - tidying up: lyric sites leave notes in the text

    private static let PARTS = "intro|outro|verse|chorus|pre-?chorus|post-?chorus|hook|bridge|refrain|interlude"
    private static let NOTES = [
        Pattern("^\\s*[\\[<{\\u3010].*[\\]>}\\u3011]\\s*$"), // "[Verse 1: Common]"
        Pattern("(?i)^\\s*\\(?\\s*(\(PARTS)|skit|break|instrumental|samples?|interpolations?|spoken|producers?|writers?|composers?|lyricists?|arrangers?|engineers?|vocals?|produced by|written by|composed by|arranged by|mixed by|mastered by|recorded by|lyrics by|music by|published by)\\b[^:\\uFF1A]{0,40}[:\\uFF1A].*$"),
        Pattern("(?i)^\\s*([(\\uFF08].*[)\\uFF09]\\s*)?(\(PARTS))\\s*\\d*\\s*(repeats?\\s*\\d*\\s*x?\\d*)?\\s*([(\\uFF08].*[)\\uFF09])?\\s*$"),
        Pattern("^.{1,80}[(（]\\d{4}[)）]\\s*[—–-]\\s*.{1,60}$"), // a sampled song, credited on its own line
        Pattern("^\\s*\\(.*[:\\uFF1A]\\s*\\)\\s*$"), // "(Kanye West (John Legend):)"
    ]
    private static let NOTE = Pattern("(?i)\\b(samples?|adlibs?|ad-libs?|repeats?|\\d+x|x\\d+|instrumental|interpolations?|skit|spoken|\(PARTS))\\b")
    private static let WHOLE = Pattern("^\\s*[(\\uFF08][^)\\uFF09]*[)\\uFF09]\\s*$")
    private static let SPEAKER = Pattern("^\\s*[A-Z]{1,2}(/[A-Z]{1,2})*[:\\uFF1A]\\s*")
    private static let INLINE = Pattern("\\s*[\\[\\u3010][^\\]\\u3011]*[\\]\\u3011]")

    private static func unescape(_ s: String) -> String {
        guard s.contains("&") else { return s }
        return [("&#39;", "'"), ("&apos;", "'"), ("&quot;", "\""), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")].reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
    /// Letters that lines are broken between, without spaces: Chinese, Japanese, and the like.
    private static func standsAlone(_ c: Character) -> Bool { let v = c.unicodeScalars.first!.value; return (0x2E80...0x9FFF).contains(v) || (0xF900...0xFAFF).contains(v) || (0xFF00...0xFFEF).contains(v) }

    /// Every source has its own idea of a word: spaces in front of it, spaces that don't look like one, a whole line as one, or no spaces at
    /// all. Afterwards a space is always a plain one at the end of a word, so a line can be broken there.
    static func even(_ words: [Word]) -> [Word] {
        var out: [Word] = []
        for w in words {
            // What belongs together, each with the space after it.
            var parts: [String] = []
            var fresh = true
            let many = w.text.count > 24
            for c in w.text {
                if c.isWhitespace || c == "\u{a0}" {
                    if !parts.isEmpty { if !parts.last!.hasSuffix(" ") { parts[parts.count - 1].append(" ") } } else if !out.isEmpty, !out.last!.text.hasSuffix(" ") { out[out.count - 1].text.append(" ") }
                    fresh = true
                    continue
                }
                // (A word nobody can fit in a line comes apart too.)
                let long = many && !parts.isEmpty && parts.last!.count >= 14
                if fresh || standsAlone(c) || !parts.isEmpty && standsAlone(parts.last!.last!) && (c.isLetter || c.isNumber) || long { parts.append("") }
                fresh = false
                parts[parts.count - 1].append(c)
            }
            func letters(_ p: String) -> Double { Double(max(p.trimmed.count, 1)) }
            let all = parts.reduce(0) { $0 + letters($1) }
            var at = w.start
            for (i, p) in parts.enumerated() {
                let long = (w.end - w.start) * letters(p) / all
                out.append(Word(text: p, start: at, end: at + long, row: w.row && i == 0))
                at += long
            }
        }
        return out
    }

    private static func isNote(_ text: String) -> Bool { NOTES.contains { $0.isIn(text) } || WHOLE.isIn(text) && NOTE.isIn(text) }

    /// Lines as they're shown, from lines as they came.
    static func clean(_ lines: [Line]) -> [Line] {
        var out: [Line] = []
        for line in lines {
            if line.isBreak { out.append(line); continue }
            let text = unescape(line.text)
            if !text.isEmpty, isNote(text) || NO_WORDS.isIn(text) { continue }
            let tidy = INLINE.replace(SPEAKER.replace(text, ""), "").replacingOccurrences(of: "()", with: "").words.joined(separator: " ")
            if tidy.isEmpty, !line.text.isBlank { continue }
            var l = line
            if tidy != l.text {
                var depth = 0, first = true
                l.words = l.words.compactMap { w in
                    var kept = ""
                    for c in unescape(w.text) { switch c { case "[", "【": depth += 1; case "]", "】": depth = max(depth - 1, 0); default: if depth == 0 { kept.append(c) } } }
                    if first { kept = SPEAKER.replace(kept, "") }
                    if kept.isBlank || kept.trimmed == "()" { return nil }
                    first = false
                    var n = w
                    n.text = kept
                    return n
                }
                l.text = tidy
            }
            l.words = even(l.words)
            out.append(splitVoices(l))
        }
        attachVoices(&out)
        // Verses are kept apart by one blank line, not two, and none at the ends.
        func blank(_ l: Line) -> Bool { !l.isBreak && l.time == nil && l.text.isEmpty }
        var tidy: [Line] = []
        for l in out where !(blank(l) && (tidy.isEmpty || blank(tidy.last!))) { tidy.append(l) }
        while let l = tidy.last, blank(l) { tidy.removeLast() }
        // Nothing but breaks isn't lyrics.
        return tidy.contains { !$0.isBreak } ? tidy : []
    }

    /// "(oh)(yeah)" without a space is one word for some sources: it comes apart between the two, and its time is shared out.
    private static func apart(_ words: [Word]) -> [Word] {
        words.flatMap { w -> [Word] in
            var parts = [""]
            for c in w.text {
                if c == "(" || c == "（", parts.last!.hasSuffix(")") || parts.last!.hasSuffix("）") { parts.append("") }
                parts[parts.count - 1].append(c)
            }
            if parts.count == 1 { return [w] }
            let n = Double(max(w.text.count, 1)), long = w.end - w.start
            var done = 0
            return parts.map { p in let from = done; done += p.count; return Word(text: p, start: w.start + long * Double(from) / n, end: w.start + long * Double(done) / n, row: w.row && from == 0) }
        }
    }

    /// Words in parentheses are a second voice: they move to a smaller line of their own, keeping their times. Each parenthesis gets a row.
    private static func splitVoices(_ l: Line) -> Line {
        func opening(_ c: Character) -> Bool { c == "(" || c == "（" }
        func closing(_ c: Character) -> Bool { c == ")" || c == "）" }
        guard l.words.contains(where: { $0.text.contains(where: opening) }) else { return l }
        var main: [Word] = [], back: [Word] = []
        var depth = 0, fresh = false
        var startsInside: Bool?
        for w in apart(l.words) {
            let opens = w.text.filter(opening).count
            let inside = depth > 0 || opens > 0
            fresh = fresh || depth == 0 && opens > 0
            depth = max(depth + opens - w.text.filter(closing).count, 0)
            let text = w.text.filter { !opening($0) && !closing($0) }
            if text.isBlank { continue }
            if startsInside == nil { startsInside = inside }
            var n = w
            n.text = text
            if inside { n.row = fresh && !back.isEmpty; back.append(n); fresh = false } else { main.append(n) }
        }
        var out = l
        out.words = main
        out.back = back
        out.backFirst = !main.isEmpty && startsInside == true
        return out
    }

    /// A line that's all second voice goes with the line before it; at the start of a verse, with the one after.
    private static func attachVoices(_ lines: inout [Line]) {
        func takes(_ l: Line?) -> Bool { l.map { !$0.isBreak && !$0.words.isEmpty && $0.back.isEmpty } ?? false }
        var i = 0
        while i < lines.count {
            let l = lines[i]
            if l.isBreak || !l.words.isEmpty || l.back.isEmpty { i += 1; continue }
            if i > 0, takes(lines[i - 1]) {
                lines.remove(at: i)
                lines[i - 1].back = l.back
                lines[i - 1].backFirst = false
                lines[i - 1].end = max(lines[i - 1].end, l.end)
            } else if takes(lines[safe: i + 1]) {
                lines.remove(at: i)
                lines[i].back = l.back
                lines[i].backFirst = true
                lines[i].time = l.time
            } else {
                lines[i].words = l.back
                lines[i].back = []
                i += 1
            }
        }
    }

    // MARK: - where they come from

    private static let agent = ("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) Yield/0.1")

    private static func lrclib(_ t: Track, _ length: Double) async throws -> [Line] {
        var url = "https://lrclib.net/api/get?track_name=\(Net.escape(t.title))&artist_name=\(Net.escape(t.primaryArtist))"
        if !t.album.isEmpty, t.album != "YouTube" { url += "&album_name=\(Net.escape(t.album))" }
        if length > 0 { url += "&duration=\(Int(length.rounded()))" }
        let hit: Json
        do { hit = try await Net.json(url, [agent]) } catch Trouble.status(404) { hit = .none }
        func read(_ v: Json, _ sure: Bool) -> [Line]? { v["syncedLyrics"].str.flatMap { sure && !$0.isEmpty ? parseLrc($0) : nil } ?? v["plainLyrics"].str.flatMap { $0.isEmpty ? nil : plain($0) } }
        if let found = read(hit, true) { return found }
        // Only versions as long as the audio: others would drift.
        let all = try await Net.json("https://lrclib.net/api/search?q=\(Net.escape("\(t.primaryArtist) \(cleanTitle(t.title))"))", [agent]).list
        func fits(_ v: Json) -> Bool { length <= 0 || v["duration"].num.map { abs($0 - length) <= 3 } ?? false }
        let best = all.first { $0["syncedLyrics"].str != nil && fits($0) } ?? all.first { $0["plainLyrics"].str != nil }
        return best.flatMap { read($0, fits($0)) } ?? []
    }

    private struct FromNetease: Sendable { var words: [Line] = [], lines: [Line] = [], off = Double.infinity }
    /// Every word timed, and every line; and how far its length is from the audio's.
    private static func netease(_ t: Track, _ length: Double) async throws -> FromNetease {
        let from = ("Referer", "https://music.163.com"), title = cleanTitle(t.title)
        let found = try await Net.form("https://music.163.com/api/cloudsearch/pc", [("s", "\(t.primaryArtist) \(title)"), ("type", "1"), ("limit", "10"), ("offset", "0")], [from])
        let artists = t.artist.split(separator: ",").map { squash(String($0)) }.filter { !$0.isEmpty }
        func by(_ s: Json) -> Bool { s["ar"].list.compactMap { $0["name"].str }.map(squash).contains { a in !a.isEmpty && artists.contains { a.contains($0) || $0.contains(a) } } }
        func off(_ s: Json) -> Double { length > 0 ? abs((s["dt"].num ?? 0) / 1000 - length) : 0 }
        guard let song = found.at("/result/songs").list.filter({ squash(cleanTitle($0["name"].str ?? "")) == squash(title) && by($0) && off($0) <= 3 }).min(by: { off($0) < off($1) }), let id = song["id"].long else { return FromNetease() }
        let v = try await Net.json("https://music.163.com/api/song/lyric/v1?id=\(id)&cp=false&tv=0&lv=0&rv=0&kv=0&yv=0&ytv=0&yrv=0", [from])
        let lrc = v.at("/lrc/lyric").str ?? ""
        let own = lrc.components(separatedBy: .newlines).filter { l in !(LRC.first(l.trimmed).map { CREDIT.isIn($0[3]) } ?? false) }.joined(separator: "\n")
        return FromNetease(words: v.at("/yrc/lyric").str.map { parseYrc($0, lrc) } ?? [], lines: parseLrc(own), off: off(song))
    }

    private static func youtube(_ video: String) async throws -> Lyrics? {
        let page = try await Ytm.post("next", obj(["videoId": video, "isAudioOnly": true]))
        guard let id = page.findAll("browseId").compactMap(\.str).first(where: { $0.hasPrefix("MPLY") }) else { return nil }
        let v = try await Net.post("https://music.youtube.com/youtubei/v1/browse?prettyPrint=false", obj(["browseId": id, "context": obj(["client": obj(["clientName": "ANDROID_MUSIC", "clientVersion": "7.21.50",
            "androidSdkVersion": 34, "osName": "Android", "osVersion": "14", "hl": "en", "gl": "US"])])]), [("User-Agent", "com.google.android.apps.youtube.music/7.21.50 (Linux; U; Android 14) gzip")])
        let timed = v.find("timedLyricsData")?.list ?? []
        if !timed.isEmpty {
            return Lyrics(from: "YouTube Music", kind: 1, lines: withBreaks(timed.map { l in
                func at(_ k: String) -> Double { (l["cueRange"][k].str.flatMap { Double($0) } ?? 0) / 1000 }
                let start = at("startTimeMilliseconds"), end = at("endTimeMilliseconds"), text = (l["lyricLine"].str ?? "").trimmed
                return isMusic(text) ? .pause(start, end) : Line(time: start, end: end, text: text, words: spread(text, start, end))
            }))
        }
        let text = v.find("musicDescriptionShelfRenderer").map { Ytm.text($0["description"]) } ?? ""
        return text.isBlank ? nil : Lyrics(from: "YouTube Music", kind: 2, lines: plain(text))
    }

    /// Where a downloaded song's lyrics are kept, to have them without the internet.
    private static func keptFile(_ t: Track) -> URL { Store.data.appendingPathComponent("lyrics").appendingPathComponent("\(shortName(t.key)).json") }

    static func kept(_ t: Track) -> [Lyrics]? {
        guard let d = try? Data(contentsOf: keptFile(t)), let j = try? Json.parse(d) else { return nil }
        return j.list.map { l in Lyrics(from: l["from"].str ?? "", kind: l["kind"].int ?? 2, lines: l["lines"].list.map { Line($0) }) }
    }
    static func keep(_ t: Track, _ all: [Lyrics]) {
        guard !all.isEmpty else { return }
        let f = keptFile(t)
        try? FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Json.array(all.map { l in obj(["from": l.from, "kind": l.kind, "lines": Json.array(l.lines.map(\.json))]) }).data.write(to: f, options: .atomic)
    }
    /// Gets a song's lyrics and keeps them, if they aren't yet. Whether there are any now.
    @discardableResult static func fetchToKeep(_ t: Track) async -> Bool {
        if !isKept(t), t.duration > 1, let all = try? await fetch(t, t.duration, Yt.known(t)) { keep(t, all) }
        return isKept(t)
    }
    static func dropKept(_ t: Track) { try? FileManager.default.removeItem(at: keptFile(t)) }
    static func isKept(_ t: Track) -> Bool { FileManager.default.fileExists(atPath: keptFile(t).path) }

    /// Everything there is for a song of this length, the best first. `first` hears the first timed ones as soon as they're in.
    static func fetch(_ t: Track, _ length: Double, _ video: String?, first: ((Lyrics) -> Void)? = nil) async throws -> [Lyrics] {
        let done = Guarded(false)
        async let far: Result<FromNetease, Error> = { defer { done.value = true }; do { return .success(try await netease(t, length)) } catch { return .failure(error) } }()
        var found: [Line] = []
        var trouble: Error?
        do { found = try await lrclib(t, length) } catch { trouble = error }
        var out: [Lyrics] = []
        func add(_ from: String, _ kind: Int, _ lines: [Line]) { let l = clean(lines); if !l.isEmpty { out.append(Lyrics(from: from, kind: kind, lines: l)) } }
        let timed = found.contains { $0.time != nil }
        if let first, timed, !done.value { let l = clean(found); if !l.isEmpty { first(Lyrics(from: "LRCLIB", kind: 1, lines: l)) } }
        var a = FromNetease()
        switch await far { case .success(let v): a = v; case .failure(let e): trouble = e }
        if a.off <= 1 { add("NetEase", 0, a.words) } // unforgiving: only when the length is the same
        add("LRCLIB", timed ? 1 : 2, found)
        // Nothing that's sure to fit: YouTube Music's are for the very recording that plays.
        if out.isEmpty || out[0].kind == 2, let video, let y = try? await youtube(video) { add(y.from, y.kind, y.lines) }
        add("NetEase (lines)", 1, a.lines)
        if out.isEmpty, let trouble { throw trouble }
        return out.enumerated().sorted { ($0.element.kind, $0.offset) < ($1.element.kind, $1.offset) }.map(\.element)
    }

    /// Lines in another language, through Google Translate. Only when that's switched on.
    static func translate(_ lines: [String], _ to: String) async throws -> [String] {
        try await inPlace(lines) { text in
            try await Net.form("https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=\(to)&dt=t", [("q", text)])[0].list.map { $0[0].str ?? "" }.joined()
        }
    }

    /// Asks for these lines, many at a time, and puts each answer where its line is. Empty ones aren't sent: at the start of a text they get lost, and
    /// every line after them had the next one's words. If as many lines don't come back, it's asked in halves.
    static func inPlace(_ lines: [String], _ ask: (String) async throws -> String) async throws -> [String] {
        var out = [String](repeating: "", count: lines.count)
        func some(_ which: [Int]) async throws {
            let got = try await ask(which.map { lines[$0].trimmed }.joined(separator: "\n")).trimmingCharacters(in: .newlines).cut("\n").map(\.trimmed)
            if which.count == 1 { out[which[0]] = got.joined(separator: " ") }
            else if got.count == which.count { for (n, i) in which.enumerated() { out[i] = got[n] } }
            else { try await some(Array(which.prefix(which.count / 2))); try await some(Array(which.dropFirst(which.count / 2))) }
        }
        for part in lines.indices.filter({ !lines[$0].isBlank }).chunks(40) { try await some(part) }
        return out
    }
}
