import Foundation
import HeraclesCore
import Observation

/// The app's dealings with GitHub, shared by every window: whether it is
/// connected, looking at GitHub, and carrying the person's changes there.
///
/// It decides nothing about issues. The core says what to ask GitHub and
/// what an answer changes. This model does the asking, one request at a
/// time, and tells the views what is under way. The library records a
/// public change only from GitHub's answer, so while GitHub is being asked
/// the change is held here, in `pending` and `filing`, for the views to
/// show as waiting.
@MainActor
@Observable
final class GitHubModel {
    enum Connection: Equatable {
        /// This run does not connect to GitHub. The words say why.
        case unavailable(String)
        /// Nobody is signed in. With words when there is something to say
        /// about how that came to be.
        case signedOut(String?)
        /// GitHub is being asked for a code.
        case askingForCode
        /// The code is showing, and GitHub is being asked whether it has
        /// been typed.
        case waitingForCode(DeviceCode)
        case connected(login: String)
    }

    /// An issue on its way to GitHub, shown at the foot of its column until
    /// GitHub has answered.
    struct Filing: Identifiable, Equatable {
        let id: UUID
        var repoID: Int64
        var title: String
        var column: GithubColumn
    }

    private(set) var connection: Connection
    private(set) var isLooking = false
    /// When GitHub was last looked at, and to the end.
    private(set) var lastLooked: Date?
    /// What went wrong with the last look, for one quiet line on the board.
    private(set) var lookProblem: String?
    /// Cards whose move is waiting on GitHub, and the column each is shown
    /// in meanwhile.
    private(set) var pending: [String: GithubColumn] = [:]
    private(set) var filing: [Filing] = []
    /// The sign-in under way, if one is.
    private(set) var signingIn: Task<Void, Never>?
    /// How many changes are on their way to GitHub and not yet answered.
    /// Quitting waits a little for this to reach nothing.
    @ObservationIgnored private(set) var busy = 0

    /// Tells the person something went wrong with a change they made.
    @ObservationIgnored var tell: (String) -> Void = { _ in }
    /// Opens an address in the person's browser.
    @ObservationIgnored var open: (URL) -> Void = { _ in }
    /// Puts text on the clipboard.
    @ObservationIgnored var copy: (String) -> Void = { _ in }

    let store: Store

    @ObservationIgnored private var app: GitHubApp?
    @ObservationIgnored private var client: GitHubClient?
    @ObservationIgnored private var signIn: GitHubSignIn?
    @ObservationIgnored private var tokens: (any GitHubTokenStore)?
    @ObservationIgnored private var now: @Sendable () -> Date = { Date() }
    @ObservationIgnored private var repoLabels: [Int64: [String]] = [:]
    /// How many views are showing the board, or a card of it.
    @ObservationIgnored private var showing = 0
    @ObservationIgnored private var openCards: [String: Int] = [:]
    @ObservationIgnored private var watch: Task<Void, Never>?
    /// When a look was last begun, whether or not it got anywhere. The
    /// waits between looks are counted from this, so that a look that
    /// keeps failing is not tried all the more often.
    @ObservationIgnored private var lastTried: Date?
    @ObservationIgnored private var following: Task<Void, Never>?

    /// No look within this long of the last, unless one is asked for.
    private static let leastBetweenLooks: TimeInterval = 60
    /// While the board shows, GitHub is looked at this often.
    private static let betweenLooks: TimeInterval = 5 * 60

    private static let notConnected = "Heracles is not connected to GitHub, so this was not changed. Connect from the GitHub board."

    init(store: Store, unavailable why: String = "This run does not connect to GitHub.") {
        self.store = store
        connection = .unavailable(why)
    }

    /// Let this run talk to GitHub, as the registered app, through this
    /// network, keeping its sign-in there.
    func start(
        app: GitHubApp, transport: any GitHubTransport, tokens: any GitHubTokenStore,
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    ) {
        let signIn = GitHubSignIn(clientID: app.clientID, transport: transport, now: now, sleep: sleep)
        self.app = app
        self.signIn = signIn
        self.tokens = tokens
        self.now = now
        client = GitHubClient(signIn: signIn, tokens: tokens)
        connection = ((try? tokens.load()) ?? nil).map { .connected(login: $0.login) } ?? .signedOut(nil)
    }

    var isConnected: Bool {
        if case .connected = connection { true } else { false }
    }

    /// Say why this run does not connect, if it does not.
    func explain(_ why: String) {
        if case .unavailable = connection { connection = .unavailable(why) }
    }

    /// GitHub's id for the person signed in, to tell their own comments.
    var accountID: Int64? {
        guard isConnected else { return nil }
        return ((try? tokens?.load()) ?? nil)?.accountID
    }

    // MARK: Signing in and out

    /// Ask GitHub for a code, show it, and wait for it to be typed.
    func connect() {
        guard let signIn, signingIn == nil else { return }
        switch connection {
        case .unavailable, .connected, .askingForCode, .waitingForCode: return
        case .signedOut: break
        }
        connection = .askingForCode
        signingIn = Task { [weak self] in
            do {
                let code = try await signIn.requestCode()
                self?.connection = .waitingForCode(code)
                let end = try await signIn.waitForApproval(code)
                await self?.signedIn(end, with: signIn)
            } catch is CancellationError {
                // Cancelled by the person: `cancelSignIn` has said so.
            } catch {
                self?.connection = .signedOut("GitHub could not be asked for a code: \(Self.words(error))")
            }
            self?.signingIn = nil
        }
    }

    private func signedIn(_ end: SignInEnd, with signIn: GitHubSignIn) async {
        switch end {
        case .signedIn(let fresh):
            do {
                let known = try await signIn.identify(fresh)
                try tokens?.save(known)
                connection = .connected(login: known.login)
                lookProblem = nil
                await look(force: true)
            } catch {
                connection = .signedOut("GitHub signed you in, and the sign-in could not be kept: \(Self.words(error))")
            }
        case .denied:
            connection = .signedOut("The sign-in was cancelled on GitHub.")
        case .expired:
            connection = .signedOut("The code ran out before it was used. Connect again for a new one.")
        case .failed(let why):
            connection = .signedOut("GitHub would not sign you in: \(why)")
        }
    }

    /// Put the code on the clipboard and open GitHub's page for typing it.
    func copyCodeAndOpenGitHub() {
        guard case .waitingForCode(let code) = connection else { return }
        copy(code.userCode)
        open(code.verificationURL)
    }

    func cancelSignIn() {
        signingIn?.cancel()
        signingIn = nil
        switch connection {
        case .askingForCode, .waitingForCode: connection = .signedOut(nil)
        case .unavailable, .signedOut, .connected: break
        }
    }

    /// Forget the sign-in. The cards stay as they last were.
    func signOut() {
        guard tokens != nil else { return }
        try? tokens?.clear()
        connection = .signedOut(nil)
        lookProblem = nil
    }

    /// Open GitHub's page for choosing which repositories Heracles may see.
    func chooseRepositories() {
        if let app { open(app.installationsPage) }
    }

    /// Where a person withdraws Heracles' authorization altogether, which
    /// Heracles cannot do for them.
    static let authorizationsPage = URL(string: "https://github.com/settings/apps/authorizations")!

    // MARK: Looking

    /// Look at GitHub: which repositories can be seen, what changed in each
    /// since the last look, and the comments of the cards that are open. It
    /// only reads. Without `force` it does nothing within a minute of the
    /// last look.
    func look(force: Bool = false) async {
        guard isConnected, let client, !isLooking else { return }
        guard let board = try? store.githubBoard(), !board.trashed else { return }
        if !force, let last = lastTried, now().timeIntervalSince(last) < Self.leastBetweenLooks { return }
        lastTried = now()
        isLooking = true
        defer { isLooking = false }
        do {
            // Every page of what can be seen is read before any of it is
            // applied: a listing that fails part way must hide nothing.
            var listing: [String] = []
            for page in try await client.pages("/user/installations?per_page=100") {
                for installation in try Self.installations(in: page) {
                    listing += try await client.pages("/user/installations/\(installation)/repositories?per_page=100")
                }
            }
            var problem: String?
            for repo in try store.githubApplyRepositories(pages: listing) where repo.visible {
                var next: GithubRequest? = try store.githubLook(repoId: repo.id)
                while let request = next {
                    let outcome = try store.githubApply(request: request, answer: try await client.send(request))
                    if !outcome.accepted, outcome.next == nil, let message = outcome.message {
                        problem = problem ?? "\(repo.owner)/\(repo.name): \(message)"
                    }
                    next = outcome.next
                }
            }
            for taskID in openCards.keys { await loadComments(taskID, quietly: true) }
            lastLooked = now()
            lookProblem = problem
        } catch {
            lookFailed(error)
        }
    }

    private func lookFailed(_ error: any Error) {
        let at = now().formatted(date: .omitted, time: .shortened)
        switch error as? GitHubError {
        case .signInExpired:
            connection = .signedOut("GitHub wants you to sign in again.")
            lookProblem = nil
        case .notSignedIn:
            connection = .signedOut(nil)
            lookProblem = nil
        case .wait(let until):
            lookProblem = "GitHub asked Heracles to wait until \(until.formatted(date: .omitted, time: .shortened))."
        case .unreachable, .notGitHub:
            lookProblem = "Could not reach GitHub at \(at)."
        case nil:
            lookProblem = "The look at \(at) did not finish: \(Self.words(error))"
        }
    }

    private struct Installations: Decodable {
        struct Installation: Decodable {
            var id: Int64
        }
        var installations: [Installation]
    }

    /// The installations a page of GitHub's listing names. A page that
    /// cannot be read is a failure, not an empty page.
    private static func installations(in page: String) throws -> [Int64] {
        guard let listed = try? JSONDecoder().decode(Installations.self, from: Data(page.utf8)) else {
            throw GitHubError.unreachable("GitHub's list of installations could not be read.")
        }
        return listed.installations.map(\.id)
    }

    /// A view of the board has come on screen.
    func boardAppeared() {
        showing += 1
        lookSoon()
        startWatching()
    }

    func boardDisappeared() {
        showing = max(0, showing - 1)
        if showing == 0 {
            watch?.cancel()
            watch = nil
        }
    }

    /// The app has come back to the front.
    func appBecameActive() {
        if showing > 0 { lookSoon() }
    }

    /// A window on one of the board's cards counts as the board showing,
    /// and has its comments fetched.
    func cardWindowOpened(_ taskID: String) {
        openCards[taskID, default: 0] += 1
        boardAppeared()
        following = Task { [weak self, following] in
            await following?.value
            await self?.loadComments(taskID, quietly: true)
        }
    }

    func cardWindowClosed(_ taskID: String) {
        if let count = openCards[taskID] {
            openCards[taskID] = count > 1 ? count - 1 : nil
        }
        boardDisappeared()
    }

    private func lookSoon() {
        following = Task { [weak self, following] in
            await following?.value
            await self?.look()
        }
    }

    private func startWatching() {
        guard watch == nil else { return }
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self, !Task.isCancelled, self.showing > 0 else { continue }
                if let last = self.lastTried, self.now().timeIntervalSince(last) < Self.betweenLooks { continue }
                await self.look(force: true)
            }
        }
    }

    // MARK: Changes

    /// Send a request to GitHub, apply its answer, and follow whatever the
    /// answer leads to. Returns what it came to, or `nil` if GitHub could
    /// not be asked. The person is told when it did not go as asked.
    @discardableResult
    private func carryOut(_ request: GithubRequest, quietly: Bool = false) async -> GithubOutcome? {
        guard isConnected, let client else {
            if !quietly { tell(Self.notConnected) }
            return nil
        }
        busy += 1
        defer { busy -= 1 }
        do {
            var outcome = try store.githubApply(request: request, answer: try await client.send(request))
            while let next = outcome.next {
                outcome = try store.githubApply(request: next, answer: try await client.send(next))
            }
            if let message = outcome.message, !quietly { tell(message) }
            return outcome
        } catch {
            changeFailed(error, making: request.method == "POST", quietly: quietly)
            return nil
        }
    }

    private func changeFailed(_ error: any Error, making: Bool, quietly: Bool) {
        let say = { (message: String) in if !quietly { self.tell(message) } }
        switch error as? GitHubError {
        case .signInExpired:
            connection = .signedOut("GitHub wants you to sign in again.")
            say("GitHub wants you to sign in again. Nothing was changed.")
        case .notSignedIn:
            connection = .signedOut(nil)
            say(Self.notConnected)
        case .wait(let until):
            say("GitHub has asked Heracles to wait until \(until.formatted(date: .omitted, time: .shortened)). Nothing was changed.")
        case .unreachable where making:
            // It may have arrived. It is never sent again: Heracles looks.
            say("GitHub did not answer. It may or may not have been done, so Heracles is looking.")
            following = Task { [weak self, following] in
                await following?.value
                await self?.look(force: true)
            }
        case .unreachable, .notGitHub:
            say("GitHub could not be reached. Nothing was changed.")
        case nil:
            say(Self.words(error))
        }
    }

    /// What the core will not do, said to the person.
    private func refused(_ work: () throws -> Void) {
        do { try work() } catch { tell(Self.words(error)) }
    }

    /// Move a card to a column: in front of another card, or at the end. A
    /// move that is only Heracles' own is done at once, connected or not.
    /// Otherwise the card shows in its new column, waiting, until GitHub
    /// has answered.
    func move(_ taskID: String, to column: GithubColumn, before: String? = nil, duplicateOf: String? = nil) async {
        // A card whose last move GitHub has not answered stays where it
        // is shown until it has.
        guard pending[taskID] == nil else { return }
        do {
            let step = try store.githubMove(taskId: taskID, to: column, beforeId: before, duplicateOf: duplicateOf)
            guard case .ask(let request) = step else { return }
            guard isConnected else {
                tell(Self.notConnected)
                return
            }
            pending[taskID] = column
            defer { pending[taskID] = nil }
            await carryOut(request)
        } catch {
            tell(Self.words(error))
        }
    }

    /// Ask GitHub to change an issue's title. False if it did not.
    func setTitle(_ taskID: String, _ title: String) async -> Bool {
        do {
            return await carryOut(try store.githubEditTitle(taskId: taskID, title: title))?.accepted ?? false
        } catch {
            tell(Self.words(error))
            return false
        }
    }

    /// Keep a description that is being written. It goes nowhere.
    func setDraft(_ taskID: String, _ text: String?) {
        refused { _ = try store.githubSetDraft(taskId: taskID, text: text) }
    }

    /// Send the draft to GitHub as the issue's description. False if
    /// GitHub did not take it, and the draft is kept.
    func sendDescription(_ taskID: String) async -> Bool {
        do {
            return await carryOut(try store.githubSendDescription(taskId: taskID))?.accepted ?? false
        } catch {
            tell(Self.words(error))
            return false
        }
    }

    func addLabel(_ taskID: String, _ name: String) async {
        do {
            await carryOut(try store.githubAddLabel(taskId: taskID, name: name))
        } catch {
            tell(Self.words(error))
        }
    }

    func removeLabel(_ taskID: String, _ name: String) async {
        do {
            await carryOut(try store.githubRemoveLabel(taskId: taskID, name: name))
        } catch {
            tell(Self.words(error))
        }
    }

    /// The labels a repository has, to choose from. Asked for once.
    func labels(of repoID: Int64) async -> [String] {
        if let known = repoLabels[repoID] { return known }
        guard isConnected, let client, let request = try? store.githubRepoLabels(repoId: repoID),
            let answer = try? await client.send(request), answer.status == 200
        else { return [] }
        let names = githubLabelNames(body: answer.body)
        repoLabels[repoID] = names
        return names
    }

    /// Fetch an issue's comments.
    func loadComments(_ taskID: String) async {
        await loadComments(taskID, quietly: false)
    }

    private func loadComments(_ taskID: String, quietly: Bool) async {
        guard isConnected, let request = try? store.githubLoadComments(taskId: taskID) else { return }
        await carryOut(request, quietly: quietly)
    }

    /// Post a comment. False if GitHub did not take it, so that what was
    /// typed can be kept.
    func addComment(_ taskID: String, _ body: String) async -> Bool {
        do {
            return await carryOut(try store.githubAddComment(taskId: taskID, body: body))?.accepted ?? false
        } catch {
            tell(Self.words(error))
            return false
        }
    }

    func editComment(_ commentID: Int64, _ body: String) async {
        do {
            await carryOut(try store.githubEditComment(commentId: commentID, body: body))
        } catch {
            tell(Self.words(error))
        }
    }

    func deleteComment(_ commentID: Int64) async {
        do {
            await carryOut(try store.githubDeleteComment(commentId: commentID))
        } catch {
            tell(Self.words(error))
        }
    }

    /// File an issue from a column of the board. It shows at the foot of
    /// the column, waiting, until GitHub has answered. It is sent once.
    func fileIssue(in repoID: Int64, titled title: String, column: GithubColumn) async {
        do {
            let request = try store.githubNewIssue(repoId: repoID, title: title, column: column)
            guard isConnected else {
                tell(Self.notConnected)
                return
            }
            let waiting = Filing(id: UUID(), repoID: repoID, title: title, column: column)
            filing.append(waiting)
            defer { filing.removeAll { $0.id == waiting.id } }
            await carryOut(request)
        } catch {
            tell(Self.words(error))
        }
    }

    /// Take the card of an issue that has gone from GitHub off the board.
    func removeCard(_ taskID: String) {
        refused { try store.githubRemoveCard(taskId: taskID) }
    }

    private static func words(_ error: any Error) -> String {
        if case .unreachable(let why)? = error as? GitHubError { return why }
        return AppModel.words(for: error)
    }
}
