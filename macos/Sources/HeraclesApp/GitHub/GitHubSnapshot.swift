import AppKit
import HeraclesCore
import SwiftUI

extension Snapshot {
    /// The GitHub board, drawn from invented issues: before anyone has
    /// connected, while a code is waiting to be typed, and after a look.
    ///
    /// A stand-in answers as GitHub would, so the pictures are of the real
    /// board after a real look, and nothing here reaches a network or a
    /// keychain.
    static func drawGitHub(model: AppModel, to file: (String) -> URL) async throws {
        let store = model.store
        let board = try store.openGithubBoard()
        let app = GitHubApp(clientID: "snapshot", slug: "heracles-notes")
        // Named, so that the pictures do not depend on how this Mac is set.
        let light = NSAppearance(named: .aqua)
        let dark = NSAppearance(named: .darkAqua)

        // Nobody signed in: how to connect, in place of the columns.
        model.github.start(app: app, transport: InventedGitHub(), tokens: HeldSignIn(nil))
        try await draw(RootView(model: model, selecting: board.id), to: file("github-connect"), appearance: light)
        // The code showing, while GitHub is asked whether it has been typed.
        model.github.connect()
        try await draw(RootView(model: model, selecting: board.id), to: file("github-code"), appearance: dark)
        model.github.cancelSignIn()

        // Signed in, and looked at once.
        let signedIn = GitHubTokens(accessToken: "invented", login: "mossback", accountID: 502)
        model.github.start(app: app, transport: InventedGitHub(), tokens: HeldSignIn(signedIn))
        await model.github.look(force: true)

        // What is only in Heracles, on the card whose window is drawn.
        let cards = try store.githubCards()
        guard let leap = cards.first(where: { $0.number == 12 }) else { throw CocoaError(.fileReadUnknown) }
        _ = try store.updateTask(
            id: leap.taskId,
            patch: TaskPatch(
                description: "Ask whoever wrote the 2024 tables. Do not ship before the almanac goes to print.",
                dueDate: .some("2026-12-04T14:00:00.000Z"), priority: 2, reminders: ["2026-12-03T09:00:00.000Z"]))
        for (title, done) in [("Find where the year is divided", true), ("Add 2028 and 2100 to the tests", false)] {
            let sub = try store.createTask(new: NewTask(todoListId: board.id, parentTaskId: leap.taskId, title: title))
            _ = try store.updateTask(id: sub.id, patch: TaskPatch(completed: done))
        }
        _ = try store.githubSetDraft(
            taskId: leap.taskId,
            text: "February has 29 days in 2028, and the table gives it 28.\n\nSeen in the printed proof, page 14. 2100 is wrong the other way.")

        try await draw(RootView(model: model, selecting: board.id), to: file("github-window"), appearance: light)
        // The whole board, wide enough for all eight columns.
        for (name, appearance) in [("github-board", light), ("github-board-dark", dark)] {
            try await draw(
                GitHubBoardView(board: board).environment(model).frame(width: 2300, height: 640), to: file(name),
                appearance: appearance)
        }
        try await draw(
            TaskDetailView(todoListID: board.id, rootTaskID: leap.taskId).environment(model).frame(width: 600, height: 980),
            to: file("github-card"), appearance: light)
        try await draw(
            TaskDetailView(todoListID: board.id, rootTaskID: leap.taskId).environment(model).frame(width: 600, height: 980),
            to: file("github-card-dark"), appearance: dark)
    }
}

/// A sign-in held in memory, for the pictures.
private final class HeldSignIn: GitHubTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: GitHubTokens?

    init(_ tokens: GitHubTokens?) {
        self.tokens = tokens
    }

    func load() throws -> GitHubTokens? { lock.withLock { tokens } }
    func save(_ tokens: GitHubTokens) throws { lock.withLock { self.tokens = tokens } }
    func clear() throws { lock.withLock { tokens = nil } }
}

/// What GitHub would answer, for two invented repositories. Every owner,
/// repository, person and issue here is made up.
private struct InventedGitHub: GitHubTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url ?? URL(fileURLWithPath: "/")
        let path = url.path
        let query = url.query ?? ""
        let body: String
        if path == "/login/device/code" {
            body = #"{"device_code": "invented", "user_code": "WDJB-MJHT", "verification_uri": "https://github.com/login/device", "expires_in": 900, "interval": 5}"#
        } else if path == "/login/oauth/access_token" {
            body = #"{"error": "authorization_pending"}"#
        } else if path == "/user/installations" {
            body = #"{"total_count": 1, "installations": [{"id": 9}]}"#
        } else if path.hasSuffix("/repositories") {
            body = #"{"total_count": 2, "repositories": [\#(Self.repository(7001, "almanac")), \#(Self.repository(7002, "tidepool"))]}"#
        } else if path.hasSuffix("/issues") {
            let open = query.contains("state=open")
            body = "[" + Self.issues(in: path.contains("tidepool") ? "tidepool" : "almanac", open: open).joined(separator: ",") + "]"
        } else if path.hasSuffix("/comments") {
            body = "[" + [
                Self.comment(41, "quillfeather", 503, "It is off in the 2100 table as well, the other way round.", "2026-11-20T09:12:00Z"),
                Self.comment(55, "mossback", 502, "Found it: the year is divided by four and nothing else.", "2026-11-21T16:40:00Z"),
            ].joined(separator: ",") + "]"
        } else if path.hasSuffix("/labels") {
            body = #"[{"id": 1, "name": "bug"}, {"id": 2, "name": "calendar"}, {"id": 3, "name": "help wanted"}, {"id": 4, "name": "print"}]"#
        } else {
            body = "{}"
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [:])!
        return (Data(body.utf8), response)
    }

    private static func person(_ login: String, _ id: Int) -> String {
        #"{"login": "\#(login)", "id": \#(id)}"#
    }

    private static func repository(_ id: Int, _ name: String) -> String {
        #"{"id": \#(id), "name": "\#(name)", "full_name": "fernhill/\#(name)", "owner": \#(person("fernhill", 501)), "has_issues": true, "archived": false, "disabled": false}"#
    }

    private static func comment(_ id: Int, _ author: String, _ authorID: Int, _ body: String, _ when: String) -> String {
        #"{"id": \#(id), "body": "\#(body)", "user": \#(person(author, authorID)), "created_at": "\#(when)", "updated_at": "\#(when)"}"#
    }

    /// The statuses GitHub has: its id for each, its category, and whether
    /// an issue that has it is closed, and why.
    private static let statuses: [String: (Int, String, String?)] = [
        "Backlog": (2, "backlog", nil), "Todo": (3, "planned", nil), "In progress": (4, "started", nil),
        "In review": (5, "started", nil), "Done": (6, "completed", "completed"),
        "Not planned": (7, "not_planned", "not_planned"), "Duplicate": (8, "duplicate", "duplicate"),
    ]

    private static func issue(
        _ number: Int, _ title: String, _ status: String?, labels: [String] = [], comments: Int = 0, made: String
    ) -> String {
        let detail = status.flatMap { statuses[$0] }
        let closed = detail?.2 != nil
        let now = ISO8601DateFormatter().string(from: Date())
        let statusJSON = status.flatMap { name in detail.map { #"{"id": \#($0.0), "name": "\#(name)", "category": "\#($0.1)"}"# } } ?? "null"
        let labelsJSON = labels.map { #"{"id": 1, "name": "\#($0)"}"# }.joined(separator: ",")
        return """
            {"id": \(900_000 + number), "number": \(number), "title": "\(title)", "body": "February has 29 days in 2028.",
             "state": "\(closed ? "closed" : "open")", "state_reason": \(detail?.2.map { "\"\($0)\"" } ?? "null"), "status": \(statusJSON),
             "labels": [\(labelsJSON)], "user": \(person("mossback", 502)), "comments": \(comments),
             "created_at": "\(made)", "updated_at": "\(made)", "closed_at": \(closed ? "\"\(now)\"" : "null")}
            """
    }

    private static func issues(in repository: String, open: Bool) -> [String] {
        switch (repository, open) {
        case ("almanac", true):
            [
                issue(12, "Leap years are off by one", "In progress", labels: ["bug", "calendar"], comments: 2, made: "2026-11-18T09:00:00Z"),
                issue(14, "Moon phases for the southern hemisphere", "Backlog", made: "2026-11-22T09:00:00Z"),
                issue(15, "The index skips the letter J", nil, labels: ["print"], made: "2026-11-25T09:00:00Z"),
                issue(9, "Sunrise times to the half minute", "Todo", labels: ["help wanted"], made: "2026-11-02T09:00:00Z"),
                issue(11, "Print the tide tables in two columns", "In review", labels: ["print"], made: "2026-11-10T09:00:00Z"),
                issue(16, "Saints' days: a second opinion", "Backlog", made: "2026-11-26T09:00:00Z"),
            ]
        case ("almanac", false):
            [
                issue(7, "Easter falls on the wrong Sunday in 2038", "Done", labels: ["bug"], made: "2026-10-20T09:00:00Z"),
                issue(8, "Add a page of knots", "Not planned", made: "2026-10-22T09:00:00Z"),
                issue(10, "Leap year count is wrong", "Duplicate", made: "2026-11-05T09:00:00Z"),
            ]
        case (_, true):
            [
                issue(3, "Spring tides are marked a day late", "Todo", labels: ["bug"], made: "2026-11-20T09:00:00Z"),
                issue(4, "Chart datum for the western harbour", nil, made: "2026-11-24T09:00:00Z"),
            ]
        default:
            [issue(2, "Fathoms or metres", "Done", made: "2026-10-28T09:00:00Z")]
        }
    }
}
