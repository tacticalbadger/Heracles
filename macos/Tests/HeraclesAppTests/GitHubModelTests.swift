import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// What the model does with GitHub, against a real core in a throwaway
/// folder and a network that is not one.
@MainActor
struct GitHubModelTests {
    /// What the person was told, where the model opened the browser, and
    /// what it put on the clipboard.
    final class Seen {
        var told: [String] = []
        var opened: [URL] = []
        var copied: [String] = []
    }

    let core: Store
    let model: GitHubModel
    let transport = FakeTransport()
    let clock = FakeClock()
    let keychain = MemoryTokenStore()
    let seen = Seen()

    init() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("heracles-github-tests-\(UUID().uuidString)")
        core = try Store(dataDir: directory.path)
        model = GitHubModel(store: core, unavailable: "Not in this test.")
        let seen = seen
        model.tell = { seen.told.append($0) }
        model.open = { seen.opened.append($0) }
        model.copy = { seen.copied.append($0) }
    }

    private func start(signedIn: Bool = true) throws {
        if signedIn { try keychain.save(GitHubRig().tokens()) }
        let clock = clock
        model.start(
            app: GitHubApp(clientID: "Iv23invented", slug: "heracles-notes"), transport: transport, tokens: keychain,
            now: { clock.now }, sleep: { try await clock.sleep($0) })
    }

    /// The answers a look at one repository gets: who is installed, what
    /// they can see, its open issues, and what changed lately.
    private func aLook(_ issues: [String], changed: [String] = []) {
        transport.then(
            .json(Fixture.installations([9])), .json(Fixture.repositories([Fixture.almanac])),
            .json(Fixture.list(issues)), .json(Fixture.list(changed)))
    }

    /// Signed in, with the board made and one look at these issues behind it.
    private func looked(_ issues: [String]) async throws {
        try start()
        _ = try core.openGithubBoard()
        aLook(issues)
        await model.look(force: true)
        #expect(model.lookProblem == nil)
    }

    private func column(of number: Int64) throws -> GithubColumn {
        let tie = try #require(try core.githubCards().first { $0.number == number })
        let task = try #require(try core.getTask(id: tie.taskId))
        return try #require(try core.githubBoardColumns().first { $0.columnId == task.columnId }).role
    }

    private func taskID(_ number: Int64) throws -> String {
        try #require(try core.githubCards().first { $0.number == number }).taskId
    }

    private var paths: [String] {
        transport.sent.map { sent in
            sent.url.replacingOccurrences(of: "https://api.github.com", with: "").replacingOccurrences(of: "https://github.com", with: "")
        }
    }

    // MARK: Whether it can connect

    @Test func aRunThatMayNotConnectSaysWhyAndAsksGitHubNothing() async {
        #expect(model.connection == .unavailable("Not in this test."))
        model.connect()
        await model.look(force: true)
        #expect(model.connection == .unavailable("Not in this test."))
        #expect(transport.sent.isEmpty)
    }

    @Test func startedWithNoSignInItIsSignedOut() throws {
        try start(signedIn: false)
        #expect(model.connection == .signedOut(nil))
        #expect(!model.isConnected)
    }

    @Test func startedWithASignInItIsConnectedAsThatPerson() throws {
        try start()
        #expect(model.connection == .connected(login: "mossback"))
        #expect(model.isConnected)
        #expect(model.accountID == 502)
    }

    // MARK: Signing in

    private let aCode = """
        {"device_code": "dev-invented", "user_code": "WDJB-MJHT", "verification_uri": "https://github.com/login/device",
         "expires_in": 900, "interval": 5}
        """

    @Test func connectingShowsTheCodeAndWaits() async throws {
        try start(signedIn: false)
        transport.then(.json(aCode))
        clock.hold()

        model.connect()
        await clock.untilHeld()

        guard case .waitingForCode(let code) = model.connection else {
            Issue.record("expected to be waiting for the code, got \(model.connection)")
            return
        }
        #expect(code.userCode == "WDJB-MJHT")
        // One button puts the code on the clipboard and opens GitHub's page for typing it.
        model.copyCodeAndOpenGitHub()
        #expect(seen.copied == ["WDJB-MJHT"])
        #expect(seen.opened.map(\.absoluteString) == ["https://github.com/login/device"])

        model.cancelSignIn()
        clock.letGo()
        #expect(model.connection == .signedOut(nil))
    }

    @Test func onceTheCodeIsTypedItIsSignedInKeptAndTheBoardIsLookedAt() async throws {
        try start(signedIn: false)
        _ = try core.openGithubBoard()
        transport.then(.json(aCode), .json(issued(access: "ghu_new", refresh: "ghr_new")), .json(Fixture.me))
        aLook([Fixture.issue(1)])

        model.connect()
        await model.signingIn?.value

        #expect(model.connection == .connected(login: "mossback"))
        let kept = try #require(try keychain.load())
        #expect(kept.accessToken == "ghu_new")
        #expect(kept.login == "mossback")
        #expect(kept.accountID == 502)
        // Signed in, it looks straight away.
        #expect(try core.githubCards().count == 1)
        #expect(model.signingIn == nil)
    }

    @Test func sayingNoOnGitHubLeavesItSignedOutAndSaysWhy() async throws {
        try start(signedIn: false)
        transport.then(.json(aCode), .json(#"{"error": "access_denied"}"#))

        model.connect()
        await model.signingIn?.value

        guard case .signedOut(let why?) = model.connection else {
            Issue.record("expected signed out with a reason, got \(model.connection)")
            return
        }
        #expect(!why.isEmpty)
        #expect(try keychain.load() == nil)
    }

    @Test func aCodeGitHubWillNotGiveLeavesItSignedOutWithGitHubsWords() async throws {
        try start(signedIn: false)
        transport.then(.json(#"{"error": "device_flow_disabled", "error_description": "Device Flow is not enabled."}"#))

        model.connect()
        await model.signingIn?.value

        guard case .signedOut(let why?) = model.connection else {
            Issue.record("expected signed out with a reason, got \(model.connection)")
            return
        }
        #expect(why.contains("Device Flow is not enabled."))
    }

    @Test func signingOutForgetsTheSignInAndKeepsTheCards() async throws {
        try await looked([Fixture.issue(1)])

        model.signOut()

        #expect(model.connection == .signedOut(nil))
        #expect(try keychain.load() == nil)
        #expect(try core.githubCards().count == 1)
    }

    @Test func choosingRepositoriesOpensTheRegisteredAppsPage() throws {
        try start()
        model.chooseRepositories()
        #expect(seen.opened.map(\.absoluteString) == ["https://github.com/apps/heracles-notes/installations/new"])
    }

    // MARK: Looking

    @Test func aLookListsWhatCanBeSeenAndAsksEachRepositoryForItsIssues() async throws {
        try await looked([Fixture.issue(1, "Leap years", status: "Todo"), Fixture.issue(2)])

        try #require(paths.count == 4)
        #expect(paths[0] == "/user/installations?per_page=100")
        #expect(paths[1] == "/user/installations/9/repositories?per_page=100")
        #expect(paths[2] == "/repos/fernhill/almanac/issues?state=open&sort=updated&direction=asc&per_page=100")
        #expect(paths[3].hasPrefix("/repos/fernhill/almanac/issues?state=all&sort=updated&direction=asc&per_page=100&since="))
        #expect(try column(of: 1) == .todo)
        #expect(try column(of: 2) == .new)
        #expect(model.lastLooked == clock.now)
        #expect(!model.isLooking)
    }

    @Test func withoutABoardThereIsNothingToLookFor() async throws {
        try start()
        await model.look(force: true)
        #expect(transport.sent.isEmpty)
    }

    @Test func aBoardInTheTrashIsNotLookedAt() async throws {
        try start()
        let board = try core.openGithubBoard()
        _ = try core.trashNote(id: board.id)
        await model.look(force: true)
        #expect(transport.sent.isEmpty)
    }

    @Test func aLookWithinAMinuteOfTheLastIsNotMadeUnlessAskedFor() async throws {
        try await looked([Fixture.issue(1)])
        let before = transport.sent.count

        clock.advance(30)
        await model.look()
        #expect(transport.sent.count == before)

        // The button asks whatever the time.
        transport.then(.json(Fixture.installations([9])), .json(Fixture.repositories([Fixture.almanac])), .json("[]"))
        await model.look(force: true)
        #expect(transport.sent.count == before + 3)

        // And so does the clock, a minute on.
        clock.advance(61)
        transport.then(.json(Fixture.installations([9])), .json(Fixture.repositories([Fixture.almanac])), .json("[]"))
        await model.look()
        #expect(transport.sent.count == before + 6)
    }

    @Test func aLookThatFailedIsNotTriedAgainWithinTheMinuteEither() async throws {
        try await looked([Fixture.issue(1)])
        clock.advance(120)
        transport.then(.fail(.notConnectedToInternet))
        await model.look()
        let asked = transport.sent.count

        // With no connection, coming back to the app again and again must
        // not ask GitHub again and again.
        clock.advance(20)
        await model.look()
        #expect(transport.sent.count == asked)

        clock.advance(61)
        transport.then(.json(Fixture.installations([9])), .json(Fixture.repositories([Fixture.almanac])), .json("[]"))
        await model.look()
        #expect(transport.sent.count == asked + 3)
        #expect(model.lookProblem == nil)
    }

    @Test func aLookThatCannotReachGitHubChangesNothingAndSaysSoQuietly() async throws {
        try await looked([Fixture.issue(1)])
        transport.then(.fail(.notConnectedToInternet))

        await model.look(force: true)

        #expect(model.lookProblem != nil)
        // No alert: a look every five minutes must not raise one each time.
        #expect(seen.told.isEmpty)
        #expect(try core.githubCards().count == 1)
        #expect(try core.githubRepos().allSatisfy(\.visible))
        #expect(model.connection == .connected(login: "mossback"))
    }

    @Test func aListingThatFailsPartWayHidesNothing() async throws {
        try await looked([Fixture.issue(1)])
        // GitHub says who is installed, and then fails to say what they can see.
        transport.then(.json(Fixture.installations([9])), .status(502, body: "<html>Bad gateway</html>"))

        await model.look(force: true)

        #expect(model.lookProblem != nil)
        #expect(try core.githubRepos().allSatisfy(\.visible))
        #expect(try core.githubCards().count == 1)
    }

    @Test func aRepositoryTakenAwayOnGitHubIsHiddenAtTheNextLook() async throws {
        try await looked([Fixture.issue(1)])
        transport.then(.json(Fixture.installations([9])), .json(Fixture.repositories([])))

        await model.look(force: true)

        #expect(model.lookProblem == nil)
        #expect(try core.githubCards().isEmpty)
        #expect(try core.listTasks(todoListId: try #require(try core.githubBoard()).id).count == 1)
    }

    @Test func aLookThatWorksClearsWhatWasSaidAboutTheLast() async throws {
        try await looked([Fixture.issue(1)])
        transport.then(.fail(.timedOut))
        await model.look(force: true)
        #expect(model.lookProblem != nil)

        transport.then(.json(Fixture.installations([9])), .json(Fixture.repositories([Fixture.almanac])), .json("[]"))
        await model.look(force: true)
        #expect(model.lookProblem == nil)
    }

    @Test func toldToWaitTheBoardSaysSo() async throws {
        try await looked([Fixture.issue(1)])
        transport.then(.status(403, headers: ["Retry-After": "600"], body: Fixture.refusal("You have exceeded a secondary rate limit.")))

        await model.look(force: true)

        let problem = try #require(model.lookProblem)
        #expect(problem.localizedCaseInsensitiveContains("wait"))
        #expect(seen.told.isEmpty)
    }

    @Test func aSignInGitHubNoLongerHonoursLeavesTheBoardSignedOutWithItsCards() async throws {
        try await looked([Fixture.issue(1)])
        transport.then(.status(401, body: Fixture.refusal("Bad credentials")), .json(#"{"error": "bad_refresh_token"}"#))

        await model.look(force: true)

        guard case .signedOut(let why?) = model.connection else {
            Issue.record("expected signed out with a reason, got \(model.connection)")
            return
        }
        #expect(!why.isEmpty)
        #expect(try core.githubCards().count == 1)
    }

    // MARK: Moving a card

    @Test func aMoveShowsTheCardWaitingInItsNewColumnAndThenThereForGood() async throws {
        try await looked([Fixture.issue(1, status: "Backlog")])
        let id = try taskID(1)
        let model = model
        let waiting = Waiting()
        transport.afterwards { sent in
            // While GitHub is being asked, the card is shown where it was moved to.
            waiting.set(DispatchQueue.main.sync { MainActor.assumeIsolated { model.pending[id] } })
            return .json(Fixture.issue(1, status: "In progress", updated: "2099-01-01T00:00:00Z"))
        }

        await model.move(id, to: .inProgress)

        #expect(waiting.value == .inProgress)
        #expect(model.pending.isEmpty)
        #expect(try column(of: 1) == .inProgress)
        let sent = try #require(transport.sent.last)
        #expect(sent.method == "PATCH")
        #expect(sent.url == "https://api.github.com/repos/fernhill/almanac/issues/1")
        #expect(seen.told.isEmpty)
    }

    @Test func aCardWaitingOnGitHubCannotBeMovedAgain() async throws {
        try await looked([Fixture.issue(1, status: "Backlog")])
        let id = try taskID(1)
        let model = model
        let second = Second()
        transport.afterwards { _ in
            // While the first move is on its way, the card is dropped somewhere else.
            DispatchQueue.main.sync {
                MainActor.assumeIsolated { second.set(Task { await model.move(id, to: .done) }) }
            }
            return .json(Fixture.issue(1, status: "In progress", updated: "2099-01-01T00:00:00Z"))
        }

        await model.move(id, to: .inProgress)
        await second.task?.value

        // One request, for the first move. The second was not taken up.
        #expect(transport.sent.filter { $0.method == "PATCH" }.count == 1)
        #expect(try column(of: 1) == .inProgress)
        #expect(seen.told.isEmpty)
    }

    @Test func aMoveGitHubRefusesLeavesTheCardAndTellsThePerson() async throws {
        try await looked([Fixture.issue(1, status: "Backlog")])
        transport.then(.status(403, body: Fixture.refusal("Resource not accessible by integration")))

        await model.move(try taskID(1), to: .done)

        #expect(try column(of: 1) == .new)
        #expect(model.pending.isEmpty)
        #expect(seen.told.count == 1)
        #expect(seen.told.first?.contains("Resource not accessible by integration") == true)
    }

    @Test func aMoveThatAsksGitHubNothingNeedsNoConnection() async throws {
        try await looked([Fixture.issue(1, status: "Backlog")])
        model.signOut()
        let before = transport.sent.count

        await model.move(try taskID(1), to: .backlog)

        #expect(try column(of: 1) == .backlog)
        #expect(transport.sent.count == before)
        #expect(seen.told.isEmpty)
    }

    @Test func notConnectedAMoveThatWouldChangeGitHubIsRefusedWithAMessage() async throws {
        try await looked([Fixture.issue(1, status: "Backlog")])
        model.signOut()
        let before = transport.sent.count

        await model.move(try taskID(1), to: .todo)

        #expect(try column(of: 1) == .new)
        #expect(transport.sent.count == before)
        #expect(seen.told.count == 1)
    }

    @Test func aChangeGitHubCannotBeReachedForChangesNothingAndSaysSo() async throws {
        try await looked([Fixture.issue(1, status: "Backlog")])
        transport.then(.fail(.notConnectedToInternet))

        await model.move(try taskID(1), to: .todo)

        #expect(try column(of: 1) == .new)
        #expect(seen.told.count == 1)
        #expect(model.pending.isEmpty)
    }

    @Test func anIssueGitHubCannotFindIsFollowedToTheEndAndMarkedGone() async throws {
        try await looked([Fixture.issue(1, status: "Backlog")])
        let id = try taskID(1)
        // The change, then the issue itself, then its repository.
        transport.then(
            .status(404, body: Fixture.refusal("Not Found")), .status(404, body: Fixture.refusal("Not Found")),
            .json(#"{"id": 7001, "name": "almanac", "full_name": "fernhill/almanac"}"#))

        await model.move(id, to: .todo)

        #expect(try #require(try core.githubCard(taskId: id)).gone)
        #expect(Array(paths.suffix(3)) == [
            "/repos/fernhill/almanac/issues/1", "/repos/fernhill/almanac/issues/1", "/repos/fernhill/almanac",
        ])
        #expect(seen.told.count == 1)
        #expect(seen.told.first?.contains("#1") == true)
    }

    // MARK: Text, labels and comments

    @Test func aTitleIsSentAndAnAnswerOfNoComesBackAsNo() async throws {
        try await looked([Fixture.issue(1, "As it is")])
        let id = try taskID(1)

        transport.then(.json(Fixture.issue(1, "As I would like", updated: "2099-01-01T00:00:00Z")))
        #expect(await model.setTitle(id, "As I would like"))
        #expect(try core.getTask(id: id)?.title == "As I would like")

        transport.then(.status(422, body: Fixture.refusal("Validation Failed")))
        #expect(await model.setTitle(id, "Something else") == false)
        #expect(try core.getTask(id: id)?.title == "As I would like")
        #expect(seen.told.count == 1)
    }

    @Test func aDraftIsKeptWithNoConnectionAndSentWhenAskedTo() async throws {
        try await looked([Fixture.issue(1, body: "Old.")])
        let id = try taskID(1)
        let before = transport.sent.count

        model.setDraft(id, "New.")
        #expect(try core.githubCard(taskId: id)?.draft == "New.")
        #expect(transport.sent.count == before)

        transport.then(.json(Fixture.issue(1, body: "New.", updated: "2099-01-01T00:00:00Z")))
        #expect(await model.sendDescription(id))
        let after = try #require(try core.githubCard(taskId: id))
        #expect(after.body == "New.")
        #expect(after.draft == nil)
        #expect(transport.sent.last?.body == #"{"body":"New."}"#)
    }

    @Test func aRepositorysLabelsAreAskedForOnceAndRemembered() async throws {
        try await looked([Fixture.issue(1)])
        transport.then(.json(#"[{"id": 1, "name": "bug", "color": "d73a4a"}, {"id": 2, "name": "help wanted", "color": "008672"}]"#))

        #expect(await model.labels(of: 7001) == ["bug", "help wanted"])
        let asked = transport.sent.count
        #expect(await model.labels(of: 7001) == ["bug", "help wanted"])
        #expect(transport.sent.count == asked)
        #expect(paths.last == "/repos/fernhill/almanac/labels?per_page=100")
    }

    @Test func addingAndRemovingALabelTakesTheLabelsGitHubAnswersWith() async throws {
        try await looked([Fixture.issue(1, labels: ["calendar"])])
        let id = try taskID(1)

        transport.then(.json(#"[{"id": 1, "name": "calendar"}, {"id": 2, "name": "bug"}]"#))
        await model.addLabel(id, "bug")
        #expect(try core.getTask(id: id)?.labels == ["calendar", "bug"])

        transport.then(.json(#"[{"id": 2, "name": "bug"}]"#))
        await model.removeLabel(id, "calendar")
        #expect(try core.getTask(id: id)?.labels == ["bug"])
        #expect(transport.sent.last?.method == "DELETE")
    }

    @Test func openingACardsWindowFetchesItsCommentsAndCountsAsLooking() async throws {
        try await looked([Fixture.issue(1)])
        let id = try taskID(1)
        transport.then(.json(Fixture.list([Fixture.comment(41, by: ("quillfeather", 503), "Seen here too.")])))

        await model.loadComments(id)

        let comments = try core.githubComments(taskId: id)
        #expect(comments.map(\.body) == ["Seen here too."])
        #expect(comments.map(\.author) == ["quillfeather"])
        #expect(paths.last == "/repos/fernhill/almanac/issues/1/comments?per_page=100")
    }

    @Test func aCommentIsPostedAndThenShown() async throws {
        try await looked([Fixture.issue(1)])
        let id = try taskID(1)
        transport.then(.json(Fixture.comment(77, by: ("mossback", 502), "On it."), status: 201))

        #expect(await model.addComment(id, "On it."))

        #expect(try core.githubComments(taskId: id).map(\.id) == [77])
        #expect(transport.sent.last?.body == #"{"body":"On it."}"#)
    }

    @Test func aCommentThatCouldNotBePostedIsNotLost() async throws {
        try await looked([Fixture.issue(1)])
        transport.then(.status(403, body: Fixture.refusal("Forbidden")))
        // The window keeps what was typed when this comes back as no.
        #expect(await model.addComment(try taskID(1), "On it.") == false)
        #expect(seen.told.count == 1)
    }

    // MARK: Filing an issue

    @Test func anIssueBeingFiledShowsAtTheFootOfItsColumnUntilGitHubAnswers() async throws {
        try await looked([])
        let model = model
        let waiting = Waiting()
        transport.afterwards { _ in
            waiting.set(DispatchQueue.main.sync { MainActor.assumeIsolated { model.filing.first?.column } })
            return .json(Fixture.issue(5, "Tide tables", status: "Todo"), status: 201)
        }

        await model.fileIssue(in: 7001, titled: "Tide tables", column: .todo)

        #expect(waiting.value == .todo)
        #expect(model.filing.isEmpty)
        #expect(try column(of: 5) == .todo)
        let sent = try #require(transport.sent.last)
        #expect(sent.method == "POST")
        #expect(sent.url == "https://api.github.com/repos/fernhill/almanac/issues")
    }

    @Test func anIssueThatMayOrMayNotHaveBeenFiledIsNotSentAgainAndIsLookedFor() async throws {
        try await looked([])
        transport.then(.fail(.timedOut))
        // The look that follows finds that GitHub did file it.
        transport.then(
            .json(Fixture.installations([9])), .json(Fixture.repositories([Fixture.almanac])),
            .json(Fixture.list([Fixture.issue(5, "Tide tables", updated: "2099-01-01T00:00:00Z")])))

        await model.fileIssue(in: 7001, titled: "Tide tables", column: .new)
        // The look that follows is on its own: wait for what it finds.
        for _ in 0..<10_000 where try core.githubCards().isEmpty { await Task.yield() }

        #expect(transport.sent.filter { $0.method == "POST" }.count == 1)
        #expect(seen.told.count == 1)
        #expect(try core.githubCards().map(\.number) == [5])
        #expect(model.filing.isEmpty)
    }

    @Test func aCardWhoseIssueHasGoneCanBeTakenOffTheBoard() async throws {
        try await looked([Fixture.issue(1, status: "Backlog")])
        let id = try taskID(1)
        transport.then(.status(404), .status(404), .json(#"{"id": 7001, "name": "almanac"}"#))
        await model.move(id, to: .todo)

        model.removeCard(id)

        #expect(try core.getTask(id: id) == nil)
    }
}

/// A task started from a closure that runs somewhere else.
private final class Second: @unchecked Sendable {
    private let lock = NSLock()
    private var held: Task<Void, Never>?
    var task: Task<Void, Never>? { lock.withLock { held } }
    func set(_ task: Task<Void, Never>) { lock.withLock { held = task } }
}

/// A value seen from a closure that runs somewhere else.
private final class Waiting: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: GithubColumn?
    var value: GithubColumn? { lock.withLock { seen } }
    func set(_ value: GithubColumn?) { lock.withLock { seen = value } }
}
