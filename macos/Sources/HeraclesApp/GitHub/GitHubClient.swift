import Foundation
import HeraclesCore

/// Talks to GitHub's API for the signed-in person.
///
/// It sends the requests the core builds and brings back the answers, and
/// decides nothing about issues. What it does look after is the sign-in,
/// which it renews before it runs out, and the manners GitHub asks of a
/// client: one request at a time, a second between changes, waiting when
/// told to. It never sends a request twice on its own, except when GitHub
/// has said the sign-in was no good, which means the request was not
/// carried out.
actor GitHubClient {
    static let api = "https://api.github.com"
    static let apiVersion = "2026-03-10"
    /// GitHub asks every client to say what it is.
    static let userAgent =
        "Heracles/" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")

    /// A sign-in with less than this left is renewed before it is used.
    private static let renewWithin: TimeInterval = 5 * 60
    /// The least time between two changes.
    private static let betweenChanges: TimeInterval = 1
    /// The most pages of one listing that are followed.
    private static let mostPages = 50

    private let signIn: GitHubSignIn
    private let tokens: any GitHubTokenStore
    private let transport: any GitHubTransport
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (TimeInterval) async throws -> Void

    /// The request that is last in line.
    private var tail: Task<Void, Never>?
    private var lastChange: Date?
    /// GitHub has asked for nothing more until then.
    private var waitUntil: Date?

    init(signIn: GitHubSignIn, tokens: any GitHubTokenStore) {
        self.signIn = signIn
        self.tokens = tokens
        transport = signIn.transport
        now = signIn.now
        sleep = signIn.sleep
    }

    /// The headers every request to GitHub's API carries.
    static func dress(_ request: inout URLRequest) {
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue(apiVersion, forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
    }

    /// Send a request the core built, and bring back GitHub's answer:
    /// whatever its status, unless the status is about the sign-in or about
    /// waiting, which are this client's business.
    func send(_ request: GithubRequest) async throws -> GithubAnswer {
        try await inTurn {
            guard let url = Self.address(request.path) else { throw GitHubError.notGitHub }
            let (data, response) = try await self.exchange(
                url: url, method: request.method, body: request.body, tag: request.ifNoneMatch)
            return GithubAnswer(
                status: UInt16(clamping: response.statusCode), etag: response.value(forHTTPHeaderField: "Etag"),
                body: String(decoding: data, as: UTF8.self))
        }
    }

    /// Every page of a listing, by following GitHub's own link to the next.
    /// A page GitHub does not give is a failure, never an empty listing.
    func pages(_ path: String) async throws -> [String] {
        try await inTurn {
            guard var url = Self.address(path) else { throw GitHubError.notGitHub }
            var bodies: [String] = []
            while bodies.count < Self.mostPages {
                let (data, response) = try await self.exchange(url: url, method: "GET", body: nil, tag: nil)
                guard response.statusCode == 200 else {
                    throw GitHubError.unreachable("GitHub answered \(response.statusCode) to a listing.")
                }
                bodies.append(String(decoding: data, as: UTF8.self))
                guard let next = Self.nextPage(response.value(forHTTPHeaderField: "Link")) else { break }
                url = next
            }
            return bodies
        }
    }

    // MARK: One at a time

    /// Run `work` when everything asked before it is done.
    private func inTurn<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let ahead = tail
        let mine = Task<T, any Error> {
            await ahead?.value
            return try await work()
        }
        tail = Task { _ = try? await mine.value }
        return try await mine.value
    }

    // MARK: A request and its answer

    /// The address a path stands for at GitHub's API, or `nil` if it would
    /// lead anywhere else.
    static func address(_ path: String) -> URL? {
        guard path.hasPrefix("/"), !path.hasPrefix("//"), !path.contains(".."), !path.contains("@"),
            let url = URL(string: api + path), isGitHubs(url)
        else { return nil }
        return url
    }

    private static func isGitHubs(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "api.github.com" && url.user == nil && url.port == nil
    }

    /// The address GitHub's `Link` header gives for the next page, if it
    /// gives one and it is GitHub's.
    static func nextPage(_ link: String?) -> URL? {
        for part in (link ?? "").split(separator: ",") {
            let pieces = part.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard pieces.contains(#"rel="next""#), let first = pieces.first, first.hasPrefix("<"), first.hasSuffix(">"),
                let url = URL(string: String(first.dropFirst().dropLast())), isGitHubs(url)
            else { continue }
            return url
        }
        return nil
    }

    private func exchange(url: URL, method: String, body: String?, tag: String?) async throws -> (Data, HTTPURLResponse) {
        if let until = waitUntil {
            guard now() >= until else { throw GitHubError.wait(until: until) }
            waitUntil = nil
        }
        var current = try await usableTokens()
        let isChange = method != "GET"
        if isChange, let last = lastChange {
            let since = now().timeIntervalSince(last)
            if since < Self.betweenChanges { try await sleep(Self.betweenChanges - since) }
        }
        var renewed = false
        while true {
            var request = URLRequest(url: url)
            request.httpMethod = method
            Self.dress(&request)
            request.setValue("Bearer \(current.accessToken)", forHTTPHeaderField: "Authorization")
            if let tag { request.setValue(tag, forHTTPHeaderField: "If-None-Match") }
            if let body {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = Data(body.utf8)
            }
            if isChange { lastChange = now() }
            let (data, response): (Data, HTTPURLResponse)
            do {
                (data, response) = try await transport.send(request)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Whether it arrived is not known. It is not sent again.
                throw GitHubError.unreachable(error.localizedDescription)
            }
            if isChange { lastChange = now() }

            if response.statusCode == 401 {
                // The sign-in was no good, so the request was not carried
                // out, and can go again with a new one. Once.
                guard !renewed else {
                    try? tokens.clear()
                    throw GitHubError.signInExpired
                }
                current = try await renew(current)
                renewed = true
                continue
            }
            if let until = Self.toldToWait(response, data, now: now()) {
                waitUntil = until
                throw GitHubError.wait(until: until)
            }
            return (data, response)
        }
    }

    // MARK: The sign-in

    private func usableTokens() async throws -> GitHubTokens {
        guard let held = try tokens.load() else { throw GitHubError.notSignedIn }
        guard let expires = held.accessExpires, expires.timeIntervalSince(now()) < Self.renewWithin else { return held }
        return try await renew(held)
    }

    /// Trade the sign-in for a new one, and keep the new one before it is
    /// used: the old one stops working the moment GitHub issues the new.
    private func renew(_ held: GitHubTokens) async throws -> GitHubTokens {
        do {
            let renewed = try await signIn.refresh(held)
            try tokens.save(renewed)
            return renewed
        } catch GitHubError.signInExpired {
            // GitHub will not renew it. It is of no more use.
            try? tokens.clear()
            throw GitHubError.signInExpired
        }
    }

    // MARK: Waiting when told

    /// When GitHub has asked for no more requests until, if this answer
    /// asks that. A refusal for any other reason is an answer like any
    /// other, and is for the core to explain.
    static func toldToWait(_ response: HTTPURLResponse, _ data: Data, now: Date) -> Date? {
        guard response.statusCode == 429 || response.statusCode == 403 else { return nil }
        if let after = response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init) {
            return now + after
        }
        if response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0",
            let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(TimeInterval.init)
        {
            return Date(timeIntervalSince1970: reset)
        }
        let saysLimit = String(decoding: data, as: UTF8.self).localizedCaseInsensitiveContains("rate limit")
        return response.statusCode == 429 || saysLimit ? now + 60 : nil
    }
}
