import Foundation

@testable import HeraclesApp

/// What the GitHub tests use in place of the network, the clock and the
/// keychain. No test here reaches GitHub or the Mac's keychain.

/// The network that is not one: it answers from a script, and remembers
/// what it was sent.
final class FakeTransport: GitHubTransport, @unchecked Sendable {
    struct Sent: Equatable, Sendable {
        var method: String
        var url: String
        var headers: [String: String]
        var body: String
    }

    struct Reply: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var body = ""
    }

    enum Step: Sendable {
        case reply(Reply)
        /// The request never gets an answer.
        case fail(URLError.Code)
    }

    private let lock = NSLock()
    private var steps: [Step] = []
    private var record: [Sent] = []
    private var active = 0
    private var mostActive = 0
    private var otherwise: (@Sendable (Sent) -> Step)?

    /// Everything sent so far, in order.
    var sent: [Sent] { lock.withLock { record } }

    /// The most requests that were ever on their way at once.
    var mostAtOnce: Int { lock.withLock { mostActive } }

    /// Answers, in the order requests arrive.
    func then(_ more: Step...) {
        lock.withLock { steps.append(contentsOf: more) }
    }

    /// What to answer once the script has run out.
    func afterwards(_ answer: @escaping @Sendable (Sent) -> Step) {
        lock.withLock { otherwise = answer }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let sent = Sent(
            method: request.httpMethod ?? "GET", url: request.url?.absoluteString ?? "",
            headers: request.allHTTPHeaderFields ?? [:], body: String(decoding: request.httpBody ?? Data(), as: UTF8.self))
        let step: Step? = lock.withLock {
            record.append(sent)
            active += 1
            mostActive = max(mostActive, active)
            return steps.isEmpty ? otherwise?(sent) : steps.removeFirst()
        }
        // Long enough for another request to overlap, if one could.
        for _ in 0..<5 { await Task.yield() }
        lock.withLock { active -= 1 }
        switch step {
        case .reply(let reply):
            let response = HTTPURLResponse(
                url: request.url ?? URL(fileURLWithPath: "/"), statusCode: reply.status, httpVersion: "HTTP/1.1",
                headerFields: reply.headers)!
            return (Data(reply.body.utf8), response)
        case .fail(let code):
            throw URLError(code)
        case nil:
            throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "the test has no answer for \(sent.url)"])
        }
    }
}

extension FakeTransport.Step {
    static func json(_ body: String, status: Int = 200, headers: [String: String] = [:]) -> FakeTransport.Step {
        .reply(FakeTransport.Reply(status: status, headers: headers, body: body))
    }

    static func status(_ status: Int, headers: [String: String] = [:], body: String = "") -> FakeTransport.Step {
        .reply(FakeTransport.Reply(status: status, headers: headers, body: body))
    }
}

/// A clock that only moves when it is slept on, and remembers each sleep.
final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var time: Date
    private var naps: [TimeInterval] = []

    init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        time = start
    }

    var now: Date { lock.withLock { time } }
    var slept: [TimeInterval] { lock.withLock { naps } }

    func sleep(_ seconds: TimeInterval) async throws {
        try Task.checkCancellation()
        // Held, a sleep does not end until it is let go: for a test that
        // wants to look around while something waits.
        while lock.withLock({ holding }) {
            lock.withLock { held = true }
            await Task.yield()
            try Task.checkCancellation()
        }
        lock.withLock {
            held = false
            naps.append(seconds)
            time += seconds
        }
    }

    private var holding = false
    private var held = false

    /// From now on a sleep does not end until `letGo()`.
    func hold() {
        lock.withLock { holding = true }
    }

    func letGo() {
        lock.withLock { holding = false }
    }

    /// Returns once something is asleep and being held there.
    func untilHeld() async {
        while !lock.withLock({ held }) { await Task.yield() }
    }

    func advance(_ seconds: TimeInterval) {
        lock.withLock { time += seconds }
    }
}

/// A keychain that is not one.
final class MemoryTokenStore: GitHubTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: GitHubTokens?
    private var writes = 0

    init(_ tokens: GitHubTokens? = nil) {
        self.tokens = tokens
    }

    /// How many times a sign-in was stored.
    var saves: Int { lock.withLock { writes } }

    func load() throws -> GitHubTokens? { lock.withLock { tokens } }

    func save(_ tokens: GitHubTokens) throws {
        lock.withLock {
            self.tokens = tokens
            writes += 1
        }
    }

    func clear() throws {
        lock.withLock { tokens = nil }
    }
}

/// The pieces a GitHub test starts from.
struct GitHubRig {
    let transport = FakeTransport()
    let clock = FakeClock()
    let store: MemoryTokenStore

    static let clientID = "Iv23invented"

    init(signedIn tokens: GitHubTokens? = nil) {
        store = MemoryTokenStore(tokens)
    }

    var signIn: GitHubSignIn {
        let clock = clock
        return GitHubSignIn(
            clientID: Self.clientID, transport: transport, now: { clock.now }, sleep: { try await clock.sleep($0) })
    }

    var client: GitHubClient { GitHubClient(signIn: signIn, tokens: store) }

    /// A sign-in with hours left on it.
    func tokens(access: String = "ghu_first", refresh: String? = "ghr_first", expiresIn seconds: TimeInterval = 8 * 3600)
        -> GitHubTokens
    {
        GitHubTokens(
            accessToken: access, accessExpires: clock.now + seconds, refreshToken: refresh,
            refreshExpires: clock.now + 15_897_600, login: "mossback", accountID: 502)
    }
}

/// GitHub's answer when it issues a sign-in.
func issued(access: String = "ghu_second", refresh: String = "ghr_second") -> String {
    """
    {"access_token": "\(access)", "expires_in": 28800, "refresh_token": "\(refresh)",
     "refresh_token_expires_in": 15897600, "scope": "", "token_type": "bearer"}
    """
}

/// GitHub's answers, written out the way GitHub writes them, for the
/// tests of what the app does with them. All of it is invented.
enum Fixture {
    static let me = #"{"login": "mossback", "id": 502, "node_id": "U_502", "type": "User", "site_admin": false}"#

    static func person(_ login: String, _ id: Int) -> String {
        #"{"login": "\#(login)", "id": \#(id), "node_id": "U_\#(id)", "type": "User", "site_admin": false}"#
    }

    /// A page of `GET /user/installations`.
    static func installations(_ ids: [Int]) -> String {
        let each = ids.map {
            #"{"id": \#($0), "app_slug": "heracles-notes", "target_type": "User", "repository_selection": "selected", "permissions": {"issues": "write", "metadata": "read"}, "account": \#(person("fernhill", 501))}"#
        }
        return #"{"total_count": \#(ids.count), "installations": [\#(each.joined(separator: ","))]}"#
    }

    /// A page of `GET /user/installations/{id}/repositories`.
    static func repositories(_ repos: [(id: Int, owner: String, name: String)]) -> String {
        let each = repos.map {
            #"{"id": \#($0.id), "node_id": "R_\#($0.id)", "name": "\#($0.name)", "full_name": "\#($0.owner)/\#($0.name)", "private": true, "owner": \#(person($0.owner, 501)), "has_issues": true, "archived": false, "disabled": false, "permissions": {"admin": true, "push": true, "triage": true, "pull": true}}"#
        }
        return #"{"total_count": \#(repos.count), "repository_selection": "selected", "repositories": [\#(each.joined(separator: ","))]}"#
    }

    static let almanac = (id: 7001, owner: "fernhill", name: "almanac")

    /// An issue of fernhill/almanac. `status` is one of GitHub's seven, or
    /// nil for an open issue without one.
    static func issue(
        _ number: Int, _ title: String? = nil, status: String? = nil, labels: [String] = [], body: String = "About it.",
        updated: String = "2026-10-02T09:00:00Z", closedAt: String? = nil, id: Int? = nil
    ) -> String {
        let known: [String: (Int, String, Bool, String?)] = [
            "Backlog": (2, "backlog", false, nil), "Todo": (3, "planned", false, nil),
            "In progress": (4, "started", false, nil), "In review": (5, "started", false, nil),
            "Done": (6, "completed", true, "completed"), "Not planned": (7, "not_planned", true, "not_planned"),
            "Duplicate": (8, "duplicate", true, "duplicate"),
        ]
        let detail = status.flatMap { known[$0] }
        let closed = detail?.2 ?? false
        let statusJSON = status.flatMap { name in detail.map { #"{"id": \#($0.0), "name": "\#(name)", "category": "\#($0.1)"}"# } } ?? "null"
        let reason = detail?.3.map { "\"\($0)\"" } ?? "null"
        let closedJSON = closed ? "\"\(closedAt ?? updated)\"" : "null"
        let labelsJSON = labels.map { #"{"id": 88, "name": "\#($0)", "color": "d73a4a", "default": false}"# }.joined(separator: ",")
        let api = "https://api.github.com/repos/fernhill/almanac/issues/\(number)"
        return """
            {"id": \(id ?? 900_000 + number), "node_id": "I_\(number)", "url": "\(api)", "html_url": "https://github.com/fernhill/almanac/issues/\(number)",
             "repository_url": "https://api.github.com/repos/fernhill/almanac", "number": \(number), "state": "\(closed ? "closed" : "open")",
             "state_reason": \(reason), "status": \(statusJSON), "title": "\(title ?? "Issue \(number)")", "body": "\(body)",
             "user": \(person("mossback", 502)), "labels": [\(labelsJSON)], "assignee": null, "assignees": [], "milestone": null,
             "locked": false, "comments": 0, "closed_at": \(closedJSON), "created_at": "2026-10-01T09:00:00Z", "updated_at": "\(updated)",
             "author_association": "OWNER"}
            """
    }

    static func list(_ items: [String]) -> String { "[" + items.joined(separator: ",") + "]" }

    static func comment(_ id: Int, by author: (String, Int), _ body: String) -> String {
        #"{"id": \#(id), "node_id": "IC_\#(id)", "body": "\#(body)", "user": \#(person(author.0, author.1)), "created_at": "2026-10-03T08:00:00Z", "updated_at": "2026-10-03T08:00:00Z", "author_association": "OWNER"}"#
    }

    static func refusal(_ message: String) -> String {
        #"{"message": "\#(message)", "documentation_url": "https://docs.github.com/rest"}"#
    }
}
