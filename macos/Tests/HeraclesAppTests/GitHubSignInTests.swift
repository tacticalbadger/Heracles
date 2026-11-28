import Foundation
import Testing

@testable import HeraclesApp

/// Signing in with a code typed at github.com: what is asked, how the
/// waiting goes, and every way it ends.
struct GitHubSignInTests {
    private let rig = GitHubRig()

    private let aCode = """
        {"device_code": "dev-invented", "user_code": "WDJB-MJHT", "verification_uri": "https://github.com/login/device",
         "expires_in": 900, "interval": 5}
        """
    private let pending = FakeTransport.Step.json(#"{"error": "authorization_pending", "error_description": "Not yet."}"#)

    private func code(expiresIn seconds: TimeInterval = 900, interval: TimeInterval = 5) -> DeviceCode {
        DeviceCode(
            deviceCode: "dev-invented", userCode: "WDJB-MJHT", verificationURL: GitHubSignIn.devicePage,
            expires: rig.clock.now + seconds, interval: interval)
    }

    /// A form body as a dictionary, so that the order of its fields does not matter.
    private func form(_ body: String) -> [String: String] {
        var fields: [String: String] = [:]
        for pair in body.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1).map { String($0).removingPercentEncoding ?? String($0) }
            fields[parts[0]] = parts.count > 1 ? parts[1] : ""
        }
        return fields
    }

    // MARK: Asking for a code

    @Test func askingForACodeNamesTheAppAndReadsWhatGitHubGives() async throws {
        rig.transport.then(.json(aCode))

        let code = try await rig.signIn.requestCode()

        #expect(code.userCode == "WDJB-MJHT")
        #expect(code.deviceCode == "dev-invented")
        #expect(code.verificationURL.absoluteString == "https://github.com/login/device")
        #expect(code.expires == rig.clock.now + 900)
        #expect(code.interval == 5)
        let sent = try #require(rig.transport.sent.first)
        #expect(sent.method == "POST")
        #expect(sent.url == "https://github.com/login/device/code")
        #expect(form(sent.body) == ["client_id": "Iv23invented"])
        #expect(sent.headers["Accept"] == "application/json")
    }

    @Test func aPageForTypingTheCodeThatIsNotGitHubsIsNotUsed() async throws {
        for address in ["https://github.example/login/device", "http://github.com/login/device", "not an address"] {
            let rig = GitHubRig()
            rig.transport.then(
                .json(
                    #"{"device_code": "d", "user_code": "ABCD-1234", "verification_uri": "\#(address)", "expires_in": 900, "interval": 5}"#
                ))
            let code = try await rig.signIn.requestCode()
            #expect(code.verificationURL.absoluteString == "https://github.com/login/device", "\(address)")
        }
    }

    @Test func anAppThatCannotSignInThisWayIsAFailureWithGitHubsWords() async {
        rig.transport.then(.json(#"{"error": "device_flow_disabled", "error_description": "Device Flow is not enabled."}"#))
        await #expect(throws: GitHubError.unreachable("Device Flow is not enabled.")) {
            _ = try await rig.signIn.requestCode()
        }
    }

    // MARK: Waiting

    @Test func waitingAsksNoFasterThanGitHubAllowsAndEndsSignedIn() async throws {
        rig.transport.then(pending, pending, .json(issued(access: "ghu_new", refresh: "ghr_new")))

        let end = try await rig.signIn.waitForApproval(code())

        // Three askings, each after the five seconds GitHub named.
        #expect(rig.clock.slept == [5, 5, 5])
        let signedIn = GitHubTokens(
            accessToken: "ghu_new", accessExpires: rig.clock.now + 28800, refreshToken: "ghr_new",
            refreshExpires: rig.clock.now + 15_897_600)
        #expect(end == .signedIn(signedIn))
    }

    @Test func eachAskingNamesTheAppTheCodeAndTheKindOfSignIn() async throws {
        rig.transport.then(.json(issued()))

        _ = try await rig.signIn.waitForApproval(code())

        let sent = try #require(rig.transport.sent.first)
        #expect(sent.method == "POST")
        #expect(sent.url == "https://github.com/login/oauth/access_token")
        #expect(
            form(sent.body) == [
                "client_id": "Iv23invented", "device_code": "dev-invented",
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
            ])
        #expect(sent.headers["Accept"] == "application/json")
    }

    @Test func toldToSlowDownItWaitsAsLongAsGitHubSays() async throws {
        rig.transport.then(
            .json(#"{"error": "slow_down", "error_description": "Too fast.", "interval": 12}"#), pending, .json(issued()))

        _ = try await rig.signIn.waitForApproval(code())

        #expect(rig.clock.slept == [5, 12, 12])
    }

    @Test func toldToSlowDownWithNoNumberItAddsFiveSeconds() async throws {
        rig.transport.then(.json(#"{"error": "slow_down"}"#), .json(issued()))

        _ = try await rig.signIn.waitForApproval(code())

        #expect(rig.clock.slept == [5, 10])
    }

    @Test func sayingNoOnGitHubEndsTheWait() async throws {
        rig.transport.then(pending, .json(#"{"error": "access_denied", "error_description": "The user cancelled."}"#))
        #expect(try await rig.signIn.waitForApproval(code()) == .denied)
        #expect(rig.transport.sent.count == 2)
    }

    @Test func aCodeGitHubSaysHasRunOutEndsTheWait() async throws {
        rig.transport.then(.json(#"{"error": "expired_token", "error_description": "Too late."}"#))
        #expect(try await rig.signIn.waitForApproval(code()) == .expired)
    }

    @Test func aCodeThatRunsOutByTheClockEndsTheWaitWithoutAskingAgain() async throws {
        rig.transport.afterwards { _ in .json(#"{"error": "authorization_pending"}"#) }

        let end = try await rig.signIn.waitForApproval(code(expiresIn: 12))

        #expect(end == .expired)
        // At 5 and at 10 seconds. At 15 the code is over, and GitHub is not asked.
        #expect(rig.transport.sent.count == 2)
    }

    @Test func anythingElseGitHubObjectsToEndsTheWaitWithItsWords() async throws {
        rig.transport.then(.json(#"{"error": "incorrect_device_code", "error_description": "The device code is not valid."}"#))
        #expect(try await rig.signIn.waitForApproval(code()) == .failed("The device code is not valid."))
    }

    @Test func aBlipOnTheNetworkDoesNotEndTheWait() async throws {
        rig.transport.then(.fail(.notConnectedToInternet), .status(502, body: "<html>Bad gateway</html>"), .json(issued()))

        let end = try await rig.signIn.waitForApproval(code())

        guard case .signedIn = end else {
            Issue.record("expected to be signed in, got \(end)")
            return
        }
        #expect(rig.transport.sent.count == 3)
    }

    @Test func cancelledTheWaitStopsAsking() async throws {
        rig.transport.afterwards { _ in .json(#"{"error": "authorization_pending"}"#) }
        let signIn = rig.signIn
        let code = code()

        let waiting = Task { try await signIn.waitForApproval(code) }
        waiting.cancel()

        await #expect(throws: CancellationError.self) { _ = try await waiting.value }
        #expect(rig.transport.sent.count <= 1)
    }

    // MARK: Whose sign-in it is

    @Test func gitHubIsAskedWhoseSignInItIs() async throws {
        rig.transport.then(.json(#"{"login": "mossback", "id": 502, "node_id": "U_502", "type": "User", "name": null}"#))
        let fresh = GitHubTokens(accessToken: "ghu_new", accessExpires: rig.clock.now + 28800, refreshToken: "ghr_new")

        let known = try await rig.signIn.identify(fresh)

        #expect(known.login == "mossback")
        #expect(known.accountID == 502)
        #expect(known.accessToken == "ghu_new")
        let sent = try #require(rig.transport.sent.first)
        #expect(sent.method == "GET")
        #expect(sent.url == "https://api.github.com/user")
        #expect(sent.headers["Authorization"] == "Bearer ghu_new")
    }

    // MARK: Renewing

    @Test func renewingSendsTheRefreshTokenAndNoSecret() async throws {
        rig.transport.then(.json(issued(access: "ghu_second", refresh: "ghr_second")))
        let old = rig.tokens()

        let new = try await rig.signIn.refresh(old)

        #expect(new.accessToken == "ghu_second")
        #expect(new.refreshToken == "ghr_second")
        #expect(new.accessExpires == rig.clock.now + 28800)
        // Still the same person's.
        #expect(new.login == "mossback")
        #expect(new.accountID == 502)
        let sent = try #require(rig.transport.sent.first)
        #expect(sent.url == "https://github.com/login/oauth/access_token")
        // A sign-in made with a typed code is renewed without the app's secret, which Heracles does not have.
        #expect(form(sent.body) == ["client_id": "Iv23invented", "grant_type": "refresh_token", "refresh_token": "ghr_first"])
    }

    @Test func aRenewalGitHubWillNotHonourIsTheEndOfTheSignIn() async {
        rig.transport.then(.json(#"{"error": "bad_refresh_token", "error_description": "The refresh token is invalid."}"#))
        let old = rig.tokens()
        await #expect(throws: GitHubError.signInExpired) { _ = try await rig.signIn.refresh(old) }
    }

    @Test func aSignInWithNothingToRenewItWithIsOver() async {
        let old = rig.tokens(refresh: nil)
        await #expect(throws: GitHubError.signInExpired) { _ = try await rig.signIn.refresh(old) }
        #expect(rig.transport.sent.isEmpty)
    }

    @Test func aRenewalThatCouldNotBeAskedForIsNotTheEndOfTheSignIn() async {
        rig.transport.then(.fail(.timedOut))
        let old = rig.tokens()
        do {
            _ = try await rig.signIn.refresh(old)
            Issue.record("expected the renewal to fail")
        } catch let error as GitHubError {
            guard case .unreachable = error else {
                Issue.record("expected unreachable, got \(error)")
                return
            }
        } catch {
            Issue.record("expected a GitHubError, got \(error)")
        }
    }
}
