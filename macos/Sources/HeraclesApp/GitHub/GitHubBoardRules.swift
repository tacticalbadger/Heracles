import Foundation
import HeraclesCore

/// What the GitHub board decides about what it shows, worked out apart
/// from its views so it can be tested.
enum GitHubBoardRules {
    /// The cards a column shows, top to bottom.
    ///
    /// - Parameters:
    ///   - tasks: every task of the board, in its stored order.
    ///   - ties: what ties a task to its issue, for the cards the board
    ///     shows. A task with none here is a subtask, or a card that is
    ///     kept and not shown.
    ///   - roles: which of the eight each column is.
    ///   - pending: cards waiting on GitHub, and the column each was moved
    ///     to. Such a card shows there, not where the library has it.
    ///   - repository: the one repository chosen, or `nil` for all.
    static func cards(
        in column: GithubColumn, tasks: [TodoTask], ties: [String: GithubCard], roles: [String: GithubColumn],
        pending: [String: GithubColumn], repository: Int64?
    ) -> [TodoTask] {
        tasks.filter { task in
            guard let tie = ties[task.id], repository == nil || tie.repoId == repository else { return false }
            let sits = pending[task.id] ?? task.columnId.flatMap { roles[$0] }
            return sits == column
        }
    }

    /// How a card names its issue: the number alone when one repository is
    /// chosen, with the repository's name when all are showing, and with
    /// its owner too when two repositories that show share a name.
    static func reference(to card: GithubCard, repos: [GithubRepo], repository: Int64?) -> String {
        let number = "#\(card.number)"
        guard repository == nil, let repo = repos.first(where: { $0.id == card.repoId }) else { return number }
        let sameName = repos.filter { $0.visible && $0.name.caseInsensitiveCompare(repo.name) == .orderedSame }
        return sameName.count > 1 ? "\(repo.owner)/\(repo.name) \(number)" : "\(repo.name) \(number)"
    }

    /// The issues a card could be a duplicate of: the other cards of its
    /// repository whose issue is still on GitHub, narrowed by what is
    /// typed, which is taken as a number or as words of the title.
    static func originals(for taskID: String, tasks: [TodoTask], ties: [String: GithubCard], matching query: String) -> [TodoTask] {
        guard let own = ties[taskID] else { return [] }
        let typed = query.trimmingCharacters(in: .whitespaces)
        let number = Int64(typed.hasPrefix("#") ? String(typed.dropFirst()) : typed)
        return tasks.filter { task in
            guard task.id != taskID, let tie = ties[task.id], tie.repoId == own.repoId, !tie.gone else { return false }
            if typed.isEmpty { return true }
            if let number { return tie.number == number }
            return task.title.localizedCaseInsensitiveContains(typed)
        }
    }

    /// The repository an issue typed on the board is filed in: the one
    /// chosen, or with all showing the one last filed in, if it still
    /// shows. With a single repository there is nothing to choose. `nil`
    /// means the person has to say.
    static func repositoryToFileIn(chosen: Int64?, last: Int64?, repos: [GithubRepo]) -> Int64? {
        if let chosen { return chosen }
        let showing = repos.filter(\.visible)
        if showing.count == 1 { return showing[0].id }
        return showing.first { $0.id == last }?.id
    }
}
