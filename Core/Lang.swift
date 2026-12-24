// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation
import Observation

/// What Yield says in other languages. The English text is the key; texts a language doesn't have stay English.
@Observable
final class Lang: @unchecked Sendable {
    static let shared = Lang()
    static let all = [("en", "English"), ("de", "Deutsch"), ("es", "Español"), ("fr", "Français"), ("it", "Italiano"), ("pt", "Português (Brasil)")]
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
/// With the things in their places: "{0}", "{1}"...
func tf(_ text: String, _ things: Any...) -> String { things.enumerated().reduce(t(text)) { $0.replacingOccurrences(of: "{\($1.offset)}", with: "\($1.element)") } }
