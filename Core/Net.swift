// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Why something couldn't be fetched.
enum Trouble: Error, CustomStringConvertible, LocalizedError {
    /// Nothing answered: no internet, or the server is gone.
    case down(String)
    case status(Int)
    /// YouTube turned every visitor away: it's refusing us for now, not this one song.
    case refused
    /// Only searches are turned away: this song would have to be looked up first. Others still play.
    case noSearch
    case noRoom
    case other(String)
    /// It was called off.
    case stopped

    var description: String {
        switch self {
        case .down(let why): return "no connection (\(why))"
        case .status(let code): return "HTTP \(code)"
        case .refused: return "YouTube refused every visitor"
        case .noSearch: return "YouTube refused the search for it"
        case .noRoom: return "the phone is full"
        case .other(let why): return why
        case .stopped: return "called off"
        }
    }
    var errorDescription: String? { description }
    var isDown: Bool { if case .down = self { return true }; return false }
    /// YouTube has had enough of this connection for now. (Otherwise: nobody answered.)
    var limited: Bool { switch self { case .refused, .noSearch, .status(403), .status(429): return true; default: return false } }

    /// The reason in a few plain words, when there's one worth saying.
    var plain: String? {
        switch self {
        case .refused, .noSearch: return "YouTube is refusing right now, try again in a minute"
        case .status(429): return "too many requests, try again in a minute"
        case .status(404), .status(410): return "it isn't there any more"
        case .down where Net.proxied: return "nothing came back through the proxy"
        case .status, .down: return "the server didn't answer"
        case .noRoom: return "there's no room left on this phone"
        case .other(let why): return why.contains("isn't there any more") ? "the file is gone" : nil
        case .stopped: return nil
        }
    }
}

func other(_ why: String) -> Trouble { .other(why) }
/// What an error says about itself.
func said(_ e: Error) -> String { (e as? Trouble)?.description ?? e.localizedDescription }

/// Web requests.
enum Net {
    static let browser = "Mozilla/5.0 (Windows NT 10.0; Win64; x64)"

    /// No cookies: YouTube hands the same visitor back to whoever returns its cookie.
    static func plain() -> URLSessionConfiguration {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.httpCookieStorage = nil
        c.urlCache = nil
        c.timeoutIntervalForRequest = 20
        c.httpMaximumConnectionsPerHost = 12
        ways.value.set(c)
        return c
    }
    private static let ways = Guarded(Ways())
    private static let sessions = Guarded<URLSession?>(nil)
    private static var session: URLSession { sessions.with { s in if let s { return s }; let new = URLSession(configuration: plain()); s = new; return new } }
    static var proxied: Bool { ways.value.proxied }

    /// Which way everything goes from now on (see Way.swift). What's under way finishes on the old one.
    static func use(_ mode: String, _ address: String, onlyYoutube: Bool) {
        let w = Ways(mode: mode, own: Way.parse(address), onlyYoutube: onlyYoutube)
        guard ways.with({ let new = $0 != w; $0 = w; return new }) else { return }
        sessions.with { let old = $0; $0 = nil; return old }?.finishTasksAndInvalidate()
        Pour.shared.renew()
    }

    /// Asks YouTube for a sign of life, the way everything goes now. Returns how many milliseconds it took.
    static func alive() async throws -> Int {
        var r = try request("https://www.youtube.com/generate_204")
        r.timeoutInterval = 12
        let since = Date()
        _ = try await send(r)
        return Int(Date().timeIntervalSince(since) * 1000)
    }

    /// Offline mode: nothing is asked of the internet.
    static var offline = false
    /// There's no internet, as far as the phone knows.
    static var lost = false
    /// Nothing can be fetched.
    static var gone: Bool { offline || lost }
    /// Told when nothing answered: whether there's internet is looked at again.
    static var doubt: () -> Void = {}

    static func allowed() throws { if offline { throw Trouble.down("offline mode is on") } }

    static func request(_ url: String, _ headers: [(String, String)] = []) throws -> URLRequest {
        guard let u = URL(string: url) else { throw other("that isn't an address: \(url.prefix(80))") }
        var r = URLRequest(url: u)
        if !headers.contains(where: { $0.0.lowercased() == "user-agent" }) { r.setValue(browser, forHTTPHeaderField: "User-Agent") }
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        return r
    }

    /// The answer, whatever it is.
    static func answer(_ r: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try allowed()
        do {
            let (d, a) = try await session.data(for: r)
            guard let h = a as? HTTPURLResponse else { throw Trouble.down("no answer") }
            return (d, h)
        } catch let e as Trouble { throw e } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled || error is CancellationError { throw Trouble.stopped }
            doubt()
            throw Trouble.down(error.localizedDescription)
        }
    }
    static func send(_ r: URLRequest) async throws -> Data {
        let (d, a) = try await answer(r)
        guard (200..<300).contains(a.statusCode) else { throw Trouble.status(a.statusCode) }
        return d
    }

    /// Where a link ends up after all it was sent on to, what the server said there, and that page.
    static func follow(_ url: String) async throws -> (at: String, status: Int, page: String) {
        let (d, a) = try await answer(request(url))
        return (a.url?.absoluteString ?? url, a.statusCode, String(decoding: d, as: UTF8.self))
    }

    static func bytes(_ url: String, _ headers: [(String, String)] = []) async throws -> Data { try await send(request(url, headers)) }
    static func text(_ url: String, _ headers: [(String, String)] = []) async throws -> String { String(decoding: try await bytes(url, headers), as: UTF8.self) }
    static func json(_ url: String, _ headers: [(String, String)] = []) async throws -> Json { try Json.parse(await bytes(url, headers)) }
    static func post(_ url: String, _ body: Json, _ headers: [(String, String)] = []) async throws -> Json {
        var r = try request(url, headers)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = body.data
        let kind = url.contains("/youtubei/v1/") ? url.after("/youtubei/v1/").before("?") : ""
        if kind.isEmpty { return try Json.parse(await send(r)) }
        try allowed()
        let search = kind == "search"
        if search, !Questions.maySearch() { throw Trouble.status(403) }
        Questions.add(kind)
        do {
            let answer = try Json.parse(await send(r))
            if search { Questions.searched(refused: false) }
            return answer
        } catch Trouble.status(let code) where code == 403 || code == 429 {
            Questions.refused(kind, code)
            if search { Questions.searched(refused: true) }
            throw Trouble.status(code)
        }
    }
    static func form(_ url: String, _ form: [(String, String)], _ headers: [(String, String)] = []) async throws -> Json {
        var r = try request(url, headers)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data(form.map { "\(escape($0.0))=\(escape($0.1))" }.joined(separator: "&").utf8)
        return try Json.parse(await send(r))
    }

    /// Opens a connection ahead of time, so the first real request doesn't wait for one.
    static func greet(_ url: String) {
        if gone { return }
        guard var r = try? request(url) else { return }
        r.httpMethod = "HEAD"
        session.dataTask(with: r).resume()
    }

    private static let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    static func escape(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: safe) ?? s }
    static func unescape(_ s: String) -> String { s.contains("%") ? s.removingPercentEncoding ?? s : s }
}

/// A big answer, taken as it comes.
final class Pour: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = Pour()
    /// (Two sessions can be there at once, and each counts its own tasks: every one gets a name of its own.)
    private struct Job { let accept: (Int) -> Bool; let take: (Data) -> Bool; let done: CheckedContinuation<Void, Error>; var why: Trouble? }
    private let jobs = Guarded<[String: Job]>([:]), number = Guarded(0)
    // (One at a time: on more lanes, two pieces of a file can change places.)
    private let sessions = Guarded<URLSession?>(nil)
    private var session: URLSession {
        sessions.with { s in
            if let s { return s }
            let q = OperationQueue()
            q.maxConcurrentOperationCount = 1
            let new = URLSession(configuration: Net.plain(), delegate: self, delegateQueue: q)
            s = new
            return new
        }
    }
    /// Another way to go: what comes next takes it.
    func renew() { sessions.with { let old = $0; $0 = nil; return old }?.finishTasksAndInvalidate() }

    /// `accept` is asked about the answer's number, `take` gets each piece and says whether it wants more.
    func run(_ r: URLRequest, accept: @escaping (Int) -> Bool, take: @escaping (Data) -> Bool) async throws {
        try Net.allowed()
        let task = session.dataTask(with: r), name = String(number.with { $0 += 1; return $0 } as Int)
        task.taskDescription = name
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                jobs.with { $0[name] = Job(accept: accept, take: take, done: c) }
                task.resume()
            }
        } onCancel: { task.cancel() }
    }

    func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive a: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let code = (a as? HTTPURLResponse)?.statusCode ?? 0
        let ok = jobs.with { j -> Bool in
            guard let job = j[t.taskDescription ?? ""] else { return false }
            if job.accept(code) { return true }
            j[t.taskDescription ?? ""]?.why = .status(code)
            return false
        }
        completionHandler(ok ? .allow : .cancel)
    }
    func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive d: Data) {
        guard let take = jobs.with({ $0[t.taskDescription ?? ""]?.take }) else { return }
        if !take(d) { t.cancel() }
    }
    func urlSession(_ s: URLSession, task t: URLSessionTask, didCompleteWithError e: Error?) {
        guard let job = jobs.with({ $0.removeValue(forKey: t.taskDescription ?? "") }) else { return }
        if let why = job.why { job.done.resume(throwing: why) }
        else if let e, (e as? URLError)?.code != .cancelled { job.done.resume(throwing: Trouble.down(e.localizedDescription)) }
        else { job.done.resume() }
    }
}

/// One answer per key: asked for twice, it's worked out once. Failures aren't remembered.
final class Once<K: Hashable & Sendable, V: Sendable>: @unchecked Sendable {
    private final class Slot { let task: Task<V, Error>; let at = Date(); var value: V?; init(_ t: Task<V, Error>) { task = t } }
    private let life: Double
    private let slots = Guarded<[K: Slot]>([:])
    /// `life`: how many seconds an answer is good for.
    init(_ life: Double) { self.life = life }

    func get(_ key: K, _ work: @escaping () async throws -> V) async throws -> V {
        let life = life
        let slot = slots.with { s -> Slot in
            if let old = s[key], Date().timeIntervalSince(old.at) < life { return old }
            let new = Slot(Task.detached { try await work() })
            s[key] = new
            return new
        }
        do {
            let v = try await slot.task.value
            slots.with { _ in slot.value = v }
            return v
        } catch {
            slots.with { if $0[key] === slot { $0[key] = nil } }
            throw error
        }
    }
    /// What's worked out already.
    func ready(_ key: K) -> V? { slots.with { s in s[key].flatMap { Date().timeIntervalSince($0.at) < life ? $0.value : nil } } }
    func forget(_ key: K) { slots.with { $0[key] = nil } }
    func clear() { slots.with { $0 = [:] } }
    func keep(_ which: (K, V?) -> Bool) { slots.with { s in for (k, v) in s where !which(k, v.value) { s[k] = nil } } }
}
