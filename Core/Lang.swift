// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation
import Observation

/// What Yield says in other languages. The English text is the key; texts a language doesn't have stay English.
@Observable
final class Lang: @unchecked Sendable {
    static let shared = Lang()
    static let all = [("en", "English"), ("de", "Deutsch"), ("es", "Español"), ("fr", "Français"), ("it", "Italiano"), ("pt", "Português (Brasil)"), ("ru", "Русский")]
    fileprivate(set) var words: [String: String] = [:]
    private(set) var code = "en"
    /// Reads a file that came with the app.
    @ObservationIgnored var file: (String) -> Data? = { _ in nil }

    /// "windows" is whatever the system speaks (the name every Yield saves it by).
    func set(_ wanted: String) {
        let system = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "en"
        let w = wanted == "windows" ? system : wanted
        let c = Lang.all.contains { $0.0 == w } ? w : "en"
        if c == code, c == "en" || !words.isEmpty { return }
        code = c
        func read(_ name: String) -> [String: String] {
            guard let d = file(name), let j = try? Json.parse(d) else { return [:] }
            return Dictionary(j.map.compactMap { k, v in v.str.map { (k, $0) } }, uniquingKeysWith: { $1 })
        }
        words = c == "en" ? [:] : read("\(c).json").merging(read("android-\(c).json")) { $1 }.merging(read("ios-\(c).json")) { $1 }
    }
}

func t(_ text: String) -> String { Lang.shared.words[text] ?? text }
/// With the things in their places: "{0}", "{1}"... A language in which a word changes with the number before it says so:
/// "{0} {0:песня|песни|песен}" is for 1, for 2 and for 5 of them.
func tf(_ text: String, _ things: Any...) -> String { things.enumerated().reduce(t(text)) { fill($0, $1.offset, "\($1.element)") } }

func fill(_ text: String, _ i: Int, _ v: String) -> String {
    var s = text
    while let at = s.range(of: "{\(i):"), let end = s.range(of: "}", range: at.upperBound..<s.endIndex) {
        let forms = s[at.upperBound..<end.lowerBound].components(separatedBy: "|")
        s.replaceSubrange(at.lowerBound..<end.upperBound, with: forms[safe: form(v)] ?? "")
    }
    return s.replacingOccurrences(of: "{\(i)}", with: v)
}

/// Which of the three forms goes with a number: 1 and 21 песня, 2 to 4 (and 1.5) песни, all others песен, "1.2M" too.
private func form(_ said: String) -> Int {
    var v = said.filter { !" \u{a0}\u{202f}".contains($0) }
    while let c = v.first, "-−+".contains(c) { v.removeFirst() }
    guard let n = Int64(v) else { return Double(v) != nil ? 1 : 2 }
    return (11...14).contains(n % 100) ? 2 : n % 10 == 1 ? 0 : (2...4).contains(n % 10) ? 1 : 2
}
