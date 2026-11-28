import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// The client: where requests go, what they carry, how the sign-in is kept
/// good, and the manners GitHub asks for.
struct GitHubClientTests {
    private func get(_ path: String, tag: String? = nil) -> GithubRequest {
        GithubRequest(method: "GET", path: path, body: nil, ifNoneMatch: tag, purpose: "test")
    }

    private func change(_ method: String = "PATCH", _ path: String = "/repos/fernhill/almanac/issues/1") -> GithubRequest {
        GithubRequest(method: method, path: path, body: #"{"title":"Leap years"}"#, ifNoneMatch: nil, purpose: "test")
    }

    private func signedIn(expiresIn seconds: TimeInterval = 8 * 3600, refresh: String? = "ghr_first") -> GitHubRig {
        // Every rig's clock starts at the same moment, so one rig's times are another's.
        GitHubRig(signedIn: GitHubRig().tokens(refresh: refresh, expiresIn: seconds))
    }

    // MARK: What a request carries

    @Test func aRequestGoesToGitHubsAPIAsTheSignedInPerson() async throws {
        let rig = signedIn()
        rig.transport.then(.json(#"[{"id": 1}]"#, headers: ["Etag": "W/\"moss\""]))

        let answer = try await rig.client.send(get("/repos/fernhill/almanac/issues?state=open"))

        #expect(answer == GithubAnswer(status: 200, etag: "W/\"moss\"", body: #"[{"id": 1}]"#))
        let sent = try #require(rig.transport.sent.first)
        #expect(sent.method == "GET")
        #expect(sent.url == "https://api.github.com/repos/fernhill/almanac/issues?state=open")
        #expect(sent.headers["Authorization"] == "Bearer ghu_first")
        #expect(sent.headers["Accept"] == "application/vnd.github+json")
        #expect(sent.headers["X-GitHub-Api-Version"] == "2026-03-10")
        #expect(sent.headers["User-Agent"]?.hasPrefix("Heracles") == true)
        #expect(sent.headers["If-None-Match"] == nil)
        #expect(sent.body.isEmpty)
    }

    @Test func aChangeCarriesItsBodyAndAQuestionItsTag() async throws {
        let rig = signedIn()
        rig.transport.then(.json("{}"), .status(304))
        let client = rig.client

        _ = try await client.send(change())
        let unchanged = try await client.send(get("/repos/fernhill/almanac/issues", tag: "W/\"moss\""))

        let sent = rig.transport.sent
        #expect(sent[0].method == "PATCH")
        #expect(sent[0].body == #"{"title":"Leap years"}"#)
        #expect(sent[0].headers["Content-Type"] == "application/json")
        #expect(sent[1].headers["If-None-Match"] == "W/\"moss\"")
        #expect(unchanged == GithubAnswer(status: 304, etag: nil, body: ""))
    }

    @Test func withoutASignInNothingIsSent() async {
        let rig = GitHubRig()
        await #expect(throws: GitHubError.notSignedIn) { _ = try await rig.client.send(get("/user")) }
        #expect(rig.transport.sent.isEmpty)
    }

    @Test func onlyGitHubIsEverAsked() async {
        let rig = signedIn()
        for path in ["https://example.com/repos", "//example.com/repos", "repos/x", "/repos/../../example", "/user@example.com/x"] {
            await #expect(throws: GitHubError.notGitHub, "\(path)") { _ = try await rig.client.send(get(path)) }
        }
        #expect(rig.transport.sent.isEmpty)
    }

    @Test func aRefusalThatIsNotALimitIsAnAnswerLikeAnyOther() async throws {
        let rig = signedIn()
        rig.transport.then(.json(#"{"message": "Resource not accessible by integration"}"#, status: 403))

        let answer = try await rig.client.send(change())

        #expect(answer.status == 403)
        #expect(answer.body.contains("Resource not accessible"))
    }

    // MARK: Keeping the sign-in good

    @Test func aSignInAboutToRunOutIsRenewedFirstAndStoredBeforeItIsUsed() async throws {
        let rig = signedIn(expiresIn: 120)
        let store = rig.store
        rig.transport.then(.json(issued(access: "ghu_second", refresh: "ghr_second")))
        // By the time GitHub's API is asked, the new sign-in is already kept.
        let kept = Kept()
        rig.transport.afterwards { sent in
            kept.set((try? store.load())?.accessToken)
            return .json("[]")
        }

        _ = try await rig.client.send(get("/user/installations"))

        let sent = rig.transport.sent
        #expect(sent.map(\.url) == ["https://github.com/login/oauth/access_token", "https://api.github.com/user/installations"])
        #expect(sent[1].headers["Authorization"] == "Bearer ghu_second")
        #expect(kept.value == "ghu_second")
        #expect(try store.load()?.refreshToken == "ghr_second")
    }

    @Test func aSignInWithTimeLeftIsNotRenewed() async throws {
        let rig = signedIn(expiresIn: 3600)
        rig.transport.then(.json("[]"))
        _ = try await rig.client.send(get("/user/installations"))
        #expect(rig.transport.sent.count == 1)
        #expect(rig.store.saves == 0)
    }

    @Test func toldTheSignInIsNoGoodItRenewsOnceAndAsksAgain() async throws {
        let rig = signedIn()
        rig.transport.then(.status(401, body: #"{"message": "Bad credentials"}"#), .json(issued()), .json(#"{"ok": true}"#))

        let answer = try await rig.client.send(change())

        #expect(answer.status == 200)
        let sent = rig.transport.sent
        #expect(sent.count == 3)
        #expect(sent[2].headers["Authorization"] == "Bearer ghu_second")
        #expect(sent[2].body == #"{"title":"Leap years"}"#)
        #expect(try rig.store.load()?.accessToken == "ghu_second")
    }

    @Test func ifGitHubStillSaysNoTheSignInIsOverAndForgotten() async throws {
        let rig = signedIn()
        rig.transport.then(.status(401), .json(issued()), .status(401))

        await #expect(throws: GitHubError.signInExpired) { _ = try await rig.client.send(get("/user")) }

        #expect(rig.transport.sent.count == 3)
        #expect(try rig.store.load() == nil)
    }

    @Test func aRenewalGitHubRefusesEndsTheSignIn() async throws {
        let rig = signedIn()
        rig.transport.then(.status(401), .json(#"{"error": "bad_refresh_token"}"#))

        await #expect(throws: GitHubError.signInExpired) { _ = try await rig.client.send(get("/user")) }

        #expect(try rig.store.load() == nil)
    }

    @Test func aRenewalThatCouldNotBeAskedForKeepsTheSignIn() async throws {
        let rig = signedIn(expiresIn: 60)
        rig.transport.then(.fail(.notConnectedToInternet))

        do {
            _ = try await rig.client.send(get("/user"))
            Issue.record("expected the request to fail")
        } catch {
            #expect(error as? GitHubError != .signInExpired)
        }
        // No connection is no reason to make the person sign in again.
        #expect(try rig.store.load()?.accessToken == "ghu_first")
    }

    // MARK: Manners

    @Test func changesAreAtLeastASecondApartAndQuestionsAreNotHeldUp() async throws {
        let rig = signedIn()
        rig.transport.afterwards { _ in .json("{}") }
        let client = rig.client

        _ = try await client.send(change())
        _ = try await client.send(get("/user"))
        _ = try await client.send(change())
        #expect(rig.clock.slept == [1])

        // Once a second has gone by on its own, there is nothing to wait for.
        rig.clock.advance(5)
        _ = try await client.send(change("POST", "/repos/fernhill/almanac/issues"))
        #expect(rig.clock.slept == [1])
    }

    @Test func requestsGoOneAtATime() async throws {
        let rig = signedIn()
        rig.transport.afterwards { _ in .json("{}") }
        let client = rig.client

        try await withThrowingTaskGroup(of: Void.self) { group in
            for number in 1...8 {
                group.addTask { _ = try await client.send(GithubRequest(method: "GET", path: "/n/\(number)", body: nil, ifNoneMatch: nil, purpose: "")) }
                // Let each be taken up before the next is made.
                await Task.yield()
            }
            try await group.waitForAll()
        }

        #expect(rig.transport.mostAtOnce == 1)
        #expect(rig.transport.sent.count == 8)
    }

    @Test func toldToWaitItSaysUntilWhenAndAsksNothingMeanwhile() async throws {
        let rig = signedIn()
        rig.transport.then(.status(403, headers: ["Retry-After": "120"], body: #"{"message": "You have exceeded a secondary rate limit."}"#))
        rig.transport.afterwards { _ in .json("{}") }
        let client = rig.client
        let until = rig.clock.now + 120

        await #expect(throws: GitHubError.wait(until: until)) { _ = try await client.send(get("/user")) }
        // Asked again too soon, it does not go to GitHub at all.
        rig.clock.advance(60)
        await #expect(throws: GitHubError.wait(until: until)) { _ = try await client.send(change()) }
        #expect(rig.transport.sent.count == 1)

        rig.clock.advance(61)
        _ = try await client.send(get("/user"))
        #expect(rig.transport.sent.count == 2)
    }

    @Test func aSpentAllowanceWaitsUntilGitHubSaysItIsBack() async throws {
        let rig = signedIn()
        let reset = rig.clock.now + 900
        rig.transport.then(
            .status(
                403, headers: ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "\(Int(reset.timeIntervalSince1970))"],
                body: #"{"message": "API rate limit exceeded"}"#))

        await #expect(throws: GitHubError.wait(until: reset)) { _ = try await rig.client.send(get("/user")) }
    }

    @Test func toldToWaitWithNoTimeItWaitsAMinute() async throws {
        let rig = signedIn()
        rig.transport.then(.status(429, body: #"{"message": "Too many requests"}"#))
        await #expect(throws: GitHubError.wait(until: rig.clock.now + 60)) { _ = try await rig.client.send(get("/user")) }
    }

    @Test func aRequestThatMakesSomethingIsNeverSentTwice() async throws {
        let rig = signedIn()
        rig.transport.then(.fail(.timedOut))
        rig.transport.afterwards { _ in .json("{}", status: 201) }

        do {
            _ = try await rig.client.send(change("POST", "/repos/fernhill/almanac/issues"))
            Issue.record("expected the request to fail")
        } catch let error as GitHubError {
            guard case .unreachable = error else {
                Issue.record("expected unreachable, got \(error)")
                return
            }
        }
        // GitHub may have filed it. Sending it again could file it twice.
        #expect(rig.transport.sent.count == 1)
    }

    // MARK: Listings

    @Test func aListingIsFollowedPageByPageByGitHubsOwnLinks() async throws {
        let rig = signedIn()
        let next = "https://api.github.com/user/installations?per_page=100&page=2"
        rig.transport.then(
            .json(#"{"page": 1}"#, headers: ["Link": "<\(next)>; rel=\"next\", <\(next)>; rel=\"last\""]),
            .json(#"{"page": 2}"#, headers: ["Link": "<https://api.github.com/user/installations?per_page=100&page=1>; rel=\"prev\""]))

        let pages = try await rig.client.pages("/user/installations?per_page=100")

        #expect(pages == [#"{"page": 1}"#, #"{"page": 2}"#])
        #expect(rig.transport.sent.map(\.url) == ["https://api.github.com/user/installations?per_page=100", next])
        #expect(rig.transport.sent[1].headers["Authorization"] == "Bearer ghu_first")
    }

    @Test func aLinkThatLeadsAwayFromGitHubIsNotFollowed() async throws {
        let rig = signedIn()
        rig.transport.then(.json(#"{"page": 1}"#, headers: ["Link": "<https://example.com/user/installations?page=2>; rel=\"next\""]))
        rig.transport.afterwards { _ in .json(#"{"stolen": true}"#) }

        let pages = try await rig.client.pages("/user/installations?per_page=100")

        #expect(pages == [#"{"page": 1}"#])
        #expect(rig.transport.sent.count == 1)
    }

    @Test func aListingGitHubRefusesIsAFailureNotAnEmptyListing() async throws {
        let rig = signedIn()
        rig.transport.then(.status(500, body: "<html>Oops</html>"))
        // An empty listing would hide every repository. A failed one must not.
        do {
            _ = try await rig.client.pages("/user/installations?per_page=100")
            Issue.record("expected the listing to fail")
        } catch let error as GitHubError {
            guard case .unreachable = error else {
                Issue.record("expected unreachable, got \(error)")
                return
            }
        }
    }
}

/// A value set from a closure that runs somewhere else.
private final class Kept: @unchecked Sendable {
    private let lock = NSLock()
    private var held: String?
    var value: String? { lock.withLock { held } }
    func set(_ value: String?) { lock.withLock { held = value } }
}
