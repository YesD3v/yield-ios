// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Network)
import Network
#endif

/// A proxy: what it speaks, where it is, and who may use it. Names are looked up at the other end: whoever needs a proxy often can't trust the
/// ones they're told here.
struct Way: Hashable, Sendable, CustomStringConvertible {
    var socks = false
    var host: String, port: Int
    var user = "", pass = ""
    /// Where it is, without who may use it: that's nobody else's business, and not the log's either.
    var description: String { "\(host):\(port)" }

    /// Reads "socks5://127.0.0.1:1080", "http://me:secret@example.com:8080", "127.0.0.1:8080", or "host:port:me:secret", as lists of proxies have it.
    static func parse(_ text: String) -> Way? {
        var s = text.trimmed
        while s.hasSuffix("/") { s.removeLast() }
        let socks: Bool
        switch s.contains("://") ? s.before("://").lowercased() : "http" {
        case "http": socks = false
        case "socks", "socks4", "socks4a", "socks5", "socks5h": socks = true
        default: return nil
        }
        let rest = s.after("://"), who = rest.contains("@") ? rest.beforeLast("@") : nil
        let parts = rest.afterLast("@").split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        guard let host = parts.first, !host.isEmpty, host.count <= 253, host.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45, 46, 95].contains($0) }),
              let p = parts[safe: 1], p.isDigits, let port = Int(p), (1...65535).contains(port) else { return nil }
        switch (parts.count, who) {
        case (2, nil): return Way(socks: socks, host: host, port: port)
        case (2, let who?): return Way(socks: socks, host: host, port: port, user: Net.unescape(who.before(":")), pass: Net.unescape(who.after(":", or: "")))
        case (4, nil): return Way(socks: socks, host: host, port: port, user: parts[2], pass: parts[3])
        default: return nil
        }
    }

    static let YOUTUBE = ["youtube.com", "youtu.be", "googlevideo.com", "ytimg.com", "youtubei.googleapis.com", "ggpht.com", "googleusercontent.com"]
    static func isYoutube(_ host: String) -> Bool { YOUTUBE.contains { host == $0 || host.hasSuffix(".\($0)") } }
}

/// Which way everything goes: the way the phone's network says ("system"), straight ("none"), or through somebody's own proxy ("own"): all of it, or only what goes to YouTube.
struct Ways: Hashable, Sendable {
    var mode = "system"
    var own: Way?
    var onlyYoutube = false
    /// Somebody's own proxy is on: when nothing answers, it may be that.
    var proxied: Bool { mode == "own" && own != nil }

    func set(_ c: URLSessionConfiguration) {
        #if canImport(Network)
        if mode == "none" { c.connectionProxyDictionary = [:] } // (nothing of the network's)
        // (Never both: with that one emptied as well, everything quietly goes past the proxy.)
        guard mode == "own", let w = own, let port = NWEndpoint.Port(rawValue: UInt16(w.port)) else { return }
        let at = NWEndpoint.hostPort(host: NWEndpoint.Host(w.host), port: port)
        var p = w.socks ? ProxyConfiguration(socksv5Proxy: at) : ProxyConfiguration(httpCONNECTProxy: at)
        if !w.user.isEmpty { p.applyCredential(username: w.user, password: w.pass) }
        // (If it's gone, nothing goes out past it.)
        p.allowFailover = false
        if onlyYoutube { p.matchDomains = Way.YOUTUBE }
        c.proxyConfigurations = [p]
        #endif
    }
}
