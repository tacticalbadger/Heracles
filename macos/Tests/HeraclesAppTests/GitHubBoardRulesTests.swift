import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// What the GitHub board decides about what it shows, apart from its views.
struct GitHubBoardRulesTests {
    private func task(_ id: String, column: String? = "c-new", parent: String? = nil, title: String = "") -> TodoTask {
        TodoTask(
            id: id, todoListId: "board", parentTaskId: parent, columnId: parent == nil ? column : nil,
            title: title.isEmpty ? id : title, description: "", completed: false, position: 0, dueDate: nil, deadline: nil,
            priority: 4, labels: [], reminders: [], location: nil, createdAt: "", updatedAt: "")
    }

    private func tie(_ id: String, repo: Int64 = 7001, number: Int64 = 1, gone: Bool = false) -> GithubCard {
        GithubCard(
            taskId: id, repoId: repo, number: number, open: true, status: nil, otherStatus: nil, body: "", draft: nil,
            bodyChangedSinceDraft: false, author: "mossback", commentCount: 0, gone: gone, closedAt: nil,
            url: "https://github.com/fernhill/almanac/issues/\(number)")
    }

    private func repo(_ id: Int64, _ owner: String, _ name: String, visible: Bool = true) -> GithubRepo {
        GithubRepo(id: id, owner: owner, name: name, visible: visible, lookedAt: nil)
    }

    private let roles: [String: GithubColumn] = ["c-new": .new, "c-todo": .todo, "c-done": .done]

    private func ties(_ list: [GithubCard]) -> [String: GithubCard] {
        Dictionary(uniqueKeysWithValues: list.map { ($0.taskId, $0) })
    }

    private func shown(
        _ column: GithubColumn, _ tasks: [TodoTask], _ cards: [GithubCard], pending: [String: GithubColumn] = [:],
        repository: Int64? = nil
    ) -> [String] {
        GitHubBoardRules.cards(in: column, tasks: tasks, ties: ties(cards), roles: roles, pending: pending, repository: repository)
            .map(\.id)
    }

    // MARK: Which cards a column shows

    @Test func aColumnShowsTheCardsThatSitInItInTheirOrder() {
        let tasks = [task("b", column: "c-todo"), task("a"), task("c", column: "c-todo")]
        let cards = [tie("a"), tie("b"), tie("c")]
        #expect(shown(.todo, tasks, cards) == ["b", "c"])
        #expect(shown(.new, tasks, cards) == ["a"])
        #expect(shown(.done, tasks, cards).isEmpty)
    }

    @Test func aCardWaitingOnGitHubShowsWhereItWasMovedToAndNotWhereItWas() {
        let tasks = [task("a"), task("b", column: "c-todo")]
        let cards = [tie("a"), tie("b")]
        #expect(shown(.todo, tasks, cards, pending: ["a": .todo]) == ["a", "b"])
        #expect(shown(.new, tasks, cards, pending: ["a": .todo]).isEmpty)
    }

    @Test func aCardTheBoardDoesNotShowIsLeftOut() {
        // No tie among those shown: its repository is hidden, or its issue was closed long ago.
        let tasks = [task("a"), task("hidden")]
        #expect(shown(.new, tasks, [tie("a")]) == ["a"])
    }

    @Test func aSubtaskIsNotACard() {
        let tasks = [task("a"), task("sub", parent: "a")]
        #expect(shown(.new, tasks, [tie("a")]) == ["a"])
    }

    @Test func withARepositoryChosenOnlyItsCardsShow() {
        let tasks = [task("a"), task("b")]
        let cards = [tie("a", repo: 7001), tie("b", repo: 7002)]
        #expect(shown(.new, tasks, cards, repository: 7002) == ["b"])
        #expect(shown(.new, tasks, cards, repository: nil) == ["a", "b"])
    }

    // MARK: How a card names its issue

    @Test func withOneRepositoryChosenACardShowsItsNumberAlone() {
        let repos = [repo(7001, "fernhill", "almanac")]
        #expect(GitHubBoardRules.reference(to: tie("a", number: 12), repos: repos, repository: 7001) == "#12")
    }

    @Test func withAllRepositoriesShowingACardNamesItsRepository() {
        let repos = [repo(7001, "fernhill", "almanac"), repo(7002, "fernhill", "tidepool")]
        #expect(GitHubBoardRules.reference(to: tie("a", number: 12), repos: repos, repository: nil) == "almanac #12")
    }

    @Test func twoRepositoriesOfOneNameAreToldApartByTheirOwners() {
        let repos = [repo(7001, "fernhill", "almanac"), repo(7003, "moorgate", "almanac"), repo(7002, "fernhill", "tidepool")]
        #expect(GitHubBoardRules.reference(to: tie("a", repo: 7003, number: 4), repos: repos, repository: nil) == "moorgate/almanac #4")
        #expect(GitHubBoardRules.reference(to: tie("b", repo: 7002, number: 5), repos: repos, repository: nil) == "tidepool #5")
        // A hidden repository of the same name is not there to be confused with.
        let oneHidden = [repo(7001, "fernhill", "almanac"), repo(7003, "moorgate", "almanac", visible: false)]
        #expect(GitHubBoardRules.reference(to: tie("a", number: 4), repos: oneHidden, repository: nil) == "almanac #4")
    }

    // MARK: What a card can be a duplicate of

    @Test func aDuplicateIsOfAnotherIssueOfTheSameRepositoryThatIsStillThere() {
        let tasks = [task("a"), task("b"), task("c"), task("d"), task("sub", parent: "b")]
        let cards = ties([tie("a", number: 1), tie("b", number: 2), tie("c", repo: 7002, number: 3), tie("d", number: 4, gone: true)])
        let found = GitHubBoardRules.originals(for: "a", tasks: tasks, ties: cards, matching: "")
        #expect(found.map(\.id) == ["b"])
    }

    @Test func theChoiceIsNarrowedByWordsOfTheTitleOrByTheNumber() {
        let tasks = [task("a"), task("b", title: "Leap years are off"), task("c", title: "Tide tables")]
        let cards = ties([tie("a", number: 1), tie("b", number: 12), tie("c", number: 7)])
        let find = { GitHubBoardRules.originals(for: "a", tasks: tasks, ties: cards, matching: $0).map(\.id) }
        #expect(find("leap") == ["b"])
        #expect(find("TABLES") == ["c"])
        #expect(find("12") == ["b"])
        #expect(find("#7") == ["c"])
        #expect(find("  ") == ["b", "c"])
        #expect(find("nothing like it").isEmpty)
    }

    // MARK: Where a new issue is filed

    @Test func anIssueIsFiledInTheRepositoryThatIsChosen() {
        let repos = [repo(7001, "fernhill", "almanac"), repo(7002, "fernhill", "tidepool")]
        #expect(GitHubBoardRules.repositoryToFileIn(chosen: 7002, last: 7001, repos: repos) == 7002)
    }

    @Test func withAllShowingItIsFiledWhereTheLastOneWasIfThatStillShows() {
        // Two that show, so there is a choice, and one that has gone out of sight.
        let repos = [
            repo(7001, "fernhill", "almanac"), repo(7002, "fernhill", "tidepool", visible: false),
            repo(7004, "fernhill", "ledger"),
        ]
        #expect(GitHubBoardRules.repositoryToFileIn(chosen: nil, last: 7001, repos: repos) == 7001)
        // Not in one that has gone out of sight, and not anywhere by a guess.
        #expect(GitHubBoardRules.repositoryToFileIn(chosen: nil, last: 7002, repos: repos) == nil)
        #expect(GitHubBoardRules.repositoryToFileIn(chosen: nil, last: nil, repos: repos) == nil)
    }

    @Test func withOnlyOneRepositoryToFileInThereIsNothingToChoose() {
        let repos = [repo(7001, "fernhill", "almanac")]
        #expect(GitHubBoardRules.repositoryToFileIn(chosen: nil, last: nil, repos: repos) == 7001)
    }
}
