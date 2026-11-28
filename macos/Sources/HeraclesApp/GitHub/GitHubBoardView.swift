import HeraclesCore
import SwiftUI

extension GithubColumn {
    /// True for the five columns whose issues are open on GitHub.
    var isOpen: Bool {
        switch self {
        case .new, .backlog, .todo, .inProgress, .inReview: true
        case .done, .notPlanned, .duplicate: false
        }
    }
}

/// The GitHub board: the issues of every repository Heracles may see, as
/// cards, in GitHub's own statuses and one more column, New, where issues
/// land. Until someone has connected, it shows how to.
///
/// A card is moved by dragging, as on a to-do board. Where the move means
/// something on GitHub, GitHub is asked, and the card shows in its new
/// column, dimmed, until GitHub has answered.
struct GitHubBoardView: View {
    @Environment(AppModel.self) private var model
    let board: Note
    /// The repository this window shows, by GitHub's id. 0 is all of them.
    @SceneStorage("heracles.github.repository") private var chosen = 0
    /// The repository an issue was last filed in while all were showing.
    @AppStorage("heracles.github.lastFiledIn") private var lastFiledIn = 0
    @State private var columns: [GithubBoardColumn] = []
    @State private var names: [String: String] = [:]
    @State private var tasks: [TodoTask] = []
    @State private var ties: [String: GithubCard] = [:]
    @State private var repos: [GithubRepo] = []
    @State private var duplicating: DuplicateChoice?
    @State private var signingOut = false
    /// False until the board has been read from the library once. Until
    /// then nothing is known about what there is to show.
    @State private var loaded = false

    private var github: GitHubModel { model.github }
    private var showing: [GithubRepo] { repos.filter(\.visible) }

    /// The one repository chosen, if it still shows. `nil` for all.
    private var repository: Int64? {
        showing.contains { $0.id == Int64(chosen) } ? Int64(chosen) : nil
    }

    /// Whether the board has nothing to show but how to connect.
    private var showsConnecting: Bool {
        switch github.connection {
        case .askingForCode, .waitingForCode: true
        case .unavailable, .signedOut: tasks.isEmpty
        case .connected: showing.isEmpty && tasks.isEmpty
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !loaded {
                // Not the connecting panel, which a board with cards never shows.
                Color.clear
            } else if showsConnecting {
                GitHubConnectView()
            } else {
                header
                if !github.isConnected { notConnected }
                columnsRow
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .disabled(board.trashed)
        // Reloads on first showing and whenever the change feed says the
        // board changed: a look, an answer from GitHub, a card reordered.
        .task(id: model.boardVersion(for: board.id)) { reload() }
        .onAppear { github.boardAppeared() }
        .onDisappear { github.boardDisappeared() }
        .sheet(item: $duplicating) { choice in
            GitHubDuplicatePicker(taskID: choice.id, tasks: tasks, ties: ties) { original in
                Task { await github.move(choice.id, to: .duplicate, before: choice.before, duplicateOf: original) }
            }
        }
        .alert("Sign out of GitHub?", isPresented: $signingOut) {
            Button("Sign Out", role: .destructive) { github.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "The cards stay as they are. To withdraw Heracles' access altogether, which only you can do, open your GitHub settings and look under Applications, then Authorized GitHub Apps."
            )
        }
    }

    private func reload() {
        columns = (try? model.store.githubBoardColumns()) ?? []
        names = Dictionary(model.columns(of: board.id).map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        tasks = model.tasks(of: board.id)
        let cards = (try? model.store.githubCards()) ?? []
        ties = Dictionary(cards.map { ($0.taskId, $0) }, uniquingKeysWith: { first, _ in first })
        repos = (try? model.store.githubRepos()) ?? []
        loaded = true
    }

    // MARK: The line above the columns

    private var header: some View {
        HStack(spacing: 12) {
            Picker("Repository", selection: $chosen) {
                Text("All repositories").tag(0)
                ForEach(showing, id: \.id) { repo in
                    Text("\(repo.owner)/\(repo.name)").tag(Int(repo.id))
                }
            }
            .labelsHidden()
            .fixedSize()
            Spacer()
            lookStatus
            Button("Look at GitHub Now", systemImage: "arrow.clockwise") {
                Task { await github.look(force: true) }
            }
            .labelStyle(.iconOnly)
            .help("Look at GitHub now")
            .disabled(!github.isConnected || github.isLooking)
            account
        }
        .padding(.horizontal, 32)
        .padding(.top, 8)
    }

    /// When GitHub was last looked at, or what went wrong with the look:
    /// one quiet line, never an alert.
    @ViewBuilder private var lookStatus: some View {
        if github.isLooking {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Looking at GitHub…")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        } else if let problem = github.lookProblem {
            Label(problem, systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .help(problem)
        } else if let last = github.lastLooked {
            // Drawn again every half minute, so that "2 minutes ago" stays true.
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text("Updated \(last.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .id(context.date)
            }
        }
    }

    @ViewBuilder private var account: some View {
        if case .connected(let login) = github.connection {
            Menu("@\(login)") {
                Button("Choose Repositories on GitHub…") { github.chooseRepositories() }
                Divider()
                Button("Sign Out…") { signingOut = true }
            }
            .fixedSize()
        }
    }

    /// Shown over cards that are kept while nobody is signed in.
    private var notConnected: some View {
        HStack(spacing: 8) {
            Image(systemName: "bolt.horizontal.circle")
            if case .unavailable(let why) = github.connection {
                Text("Not connected to GitHub: showing what Heracles last saw. \(why)")
            } else {
                Text("Not connected to GitHub: showing what Heracles last saw.")
                if case .signedOut(let why?) = github.connection { Text(why) }
                Button("Connect to GitHub") { github.connect() }
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 32)
        .padding(.top, 8)
    }

    // MARK: The columns

    private var columnsRow: some View {
        let roles = Dictionary(columns.map { ($0.columnId, $0.role) }, uniquingKeysWith: { first, _ in first })
        let counts = subtaskCounts
        return ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(columns, id: \.columnId) { column in
                    // The three closed columns are set apart from the five open ones.
                    if column.role == .done {
                        Divider().padding(.vertical, 4)
                    }
                    GitHubColumnView(
                        column: column, name: names[column.columnId] ?? "",
                        cards: GitHubBoardRules.cards(
                            in: column.role, tasks: tasks, ties: ties, roles: roles, pending: github.pending,
                            repository: repository),
                        tasks: tasks, ties: ties, repos: repos, repository: repository, subtaskCounts: counts,
                        canChange: !board.trashed, lastFiledIn: $lastFiledIn,
                        drop: { taskID, before in drop(taskID, on: column.role, before: before, roles: roles) },
                        open: { model.taskToShow = TaskWindowID(todoListID: board.id, taskID: $0) })
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 16)
        }
    }

    /// A card let go over a column. A move to Duplicate first asks which
    /// issue it duplicates, because GitHub has to be told.
    private func drop(_ taskID: String, on role: GithubColumn, before: String?, roles: [String: GithubColumn]) {
        let now = tasks.first { $0.id == taskID }?.columnId.flatMap { roles[$0] }
        if role == .duplicate, now != .duplicate {
            duplicating = DuplicateChoice(id: taskID, before: before)
        } else {
            Task { await github.move(taskID, to: role, before: before) }
        }
    }

    /// For each card, how many of its subtasks are done, and how many there are.
    private var subtaskCounts: [String: (done: Int, total: Int)] {
        var counts: [String: (done: Int, total: Int)] = [:]
        for task in tasks {
            guard let parent = task.parentTaskId else { continue }
            counts[parent, default: (0, 0)].total += 1
            if task.completed { counts[parent, default: (0, 0)].done += 1 }
        }
        return counts
    }
}

/// A card dropped on Duplicate, waiting for the issue it duplicates to be chosen.
struct DuplicateChoice: Identifiable {
    let id: String
    let before: String?
}

private struct GitHubColumnView: View {
    @Environment(AppModel.self) private var model
    let column: GithubBoardColumn
    let name: String
    let cards: [TodoTask]
    /// Every task of the board, to tell a card of this board from other
    /// text that is let go over it.
    let tasks: [TodoTask]
    let ties: [String: GithubCard]
    let repos: [GithubRepo]
    let repository: Int64?
    let subtaskCounts: [String: (done: Int, total: Int)]
    /// False for a board in the trash, which is shown and cannot be changed.
    let canChange: Bool
    @Binding var lastFiledIn: Int
    /// A card was let go here: its id, and the card it landed in front of.
    let drop: (String, String?) -> Void
    let open: (String) -> Void
    @State private var newIssue = ""
    @State private var isTargeted = false

    private var github: GitHubModel { model.github }

    /// Issues on their way to GitHub from this column.
    private var filing: [GitHubModel.Filing] {
        github.filing.filter { $0.column == column.role && (repository == nil || $0.repoID == repository) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(name).font(.headline)
                Text("\(cards.count)").foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            // The cards are made as they scroll into view: a column can hold
            // hundreds of issues.
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(cards, id: \.id) { card in
                        if let tie = ties[card.id] {
                            cardView(card, tie)
                        }
                    }
                    ForEach(filing) { issue in
                        GitHubFilingView(title: issue.title)
                    }
                    if column.role.isOpen, canChange {
                        addIssue
                    }
                }
                .padding(.bottom, 4)
            }
        }
        .padding(10)
        .frame(width: 260, alignment: .topLeading)
        .frame(minHeight: 120, maxHeight: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(isTargeted ? 0.9 : 0.5), in: RoundedRectangle(cornerRadius: 10))
        .dropDestination(for: String.self) { items, _ in
            guard canChange, let id = BoardRules.card(in: items, of: tasks) else { return false }
            drop(id, nil)
            return true
        } isTargeted: {
            isTargeted = $0
        }
    }

    private func cardView(_ card: TodoTask, _ tie: GithubCard) -> some View {
        let waiting = github.pending[card.id] != nil
        return GitHubCardView(
            card: card, tie: tie,
            reference: GitHubBoardRules.reference(to: tie, repos: repos, repository: repository),
            subtasks: subtaskCounts[card.id], waiting: waiting, canChange: canChange, open: { open(card.id) }
        )
        .onTapGesture { open(card.id) }
        .draggable(CardDrag(taskID: card.id).text)
        .dropDestination(for: String.self) { items, _ in
            guard canChange, let id = BoardRules.card(in: items, of: tasks, droppedOn: card.id) else { return false }
            drop(id, card.id)
            return true
        }
    }

    /// The field an issue is filed from, and with every repository showing,
    /// the repository it goes to.
    private var addIssue: some View {
        let showing = repos.filter(\.visible)
        let target = GitHubBoardRules.repositoryToFileIn(
            chosen: repository, last: lastFiledIn == 0 ? nil : Int64(lastFiledIn), repos: repos)
        return VStack(alignment: .leading, spacing: 2) {
            TextField("Add an issue", text: $newIssue)
                .textFieldStyle(.plain)
                .onSubmit { file(in: target) }
            if repository == nil, showing.count > 1 {
                Menu {
                    ForEach(showing, id: \.id) { repo in
                        Button("\(repo.owner)/\(repo.name)") { lastFiledIn = Int(repo.id) }
                    }
                } label: {
                    Text(showing.first { $0.id == target }.map { "in \($0.name)" } ?? "Choose a repository")
                        .font(.caption)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("The repository a new issue is filed in")
            }
        }
    }

    private func file(in repoID: Int64?) {
        let title = newIssue.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        guard let repoID else {
            model.lastError = "Choose which repository to file this issue in, under the field."
            return
        }
        newIssue = ""
        Task { await github.fileIssue(in: repoID, titled: title, column: column.role) }
    }
}

/// An issue on its way to GitHub: shown where its card will be.
private struct GitHubFilingView: View {
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel("Filing \(title) on GitHub")
    }
}

private struct GitHubCardView: View {
    @Environment(AppModel.self) private var model
    let card: TodoTask
    let tie: GithubCard
    /// Which issue it is, as the board names it: "#12", or "almanac #12".
    let reference: String
    let subtasks: (done: Int, total: Int)?
    /// GitHub is being asked to move it, and has not answered.
    let waiting: Bool
    let canChange: Bool
    let open: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if waiting {
                ProgressView().controlSize(.small)
            } else {
                // Ticking closes the issue as completed, and unticking reopens it.
                Toggle(
                    "Closed",
                    isOn: Binding(
                        get: { card.completed },
                        set: { closed in Task { await model.github.move(card.id, to: closed ? .done : .backlog) } })
                )
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(tie.gone || !canChange)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(card.title.isEmpty ? "Untitled" : card.title)
                    .strikethrough(card.completed)
                    .foregroundStyle(card.completed ? .secondary : .primary)
                // Which issue it is, as GitHub has it.
                HStack(spacing: 6) {
                    Text(reference)
                    if tie.gone {
                        Label("No longer on GitHub", systemImage: "exclamationmark.triangle")
                    }
                    if let status = tie.otherStatus {
                        Text(status).padding(.horizontal, 4).background(.quaternary, in: Capsule())
                    }
                }
                .lineLimit(1)
                .font(.caption)
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
                // What is only in Heracles, on a line of its own.
                if card.priority < 4 || card.dueDate != nil || subtasks != nil {
                    HStack(spacing: 8) {
                        if card.priority < 4 {
                            Label("P\(card.priority)", systemImage: "flag.fill")
                        }
                        if let due = card.dueDate {
                            Label(TaskDates.label(for: due), systemImage: "calendar")
                        }
                        if let subtasks {
                            Label("\(subtasks.done)/\(subtasks.total)", systemImage: "checklist")
                        }
                    }
                    .lineLimit(1)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .labelStyle(.titleAndIcon)
                }
                if !card.labels.isEmpty {
                    Text(card.labels.joined(separator: " · "))
                        .lineLimit(1)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
        .opacity(waiting ? 0.55 : 1)
        .contextMenu {
            Button("Open") { open() }
            if let url = URL(string: tie.url) {
                Button("Open on GitHub") { model.github.open(url) }
            }
            Button("Copy Link") { model.github.copy(tie.url) }
            if tie.gone {
                Divider()
                Button("Remove Card", role: .destructive) { model.github.removeCard(card.id) }
            }
        }
    }
}

/// Which issue a card is a duplicate of: GitHub has to be told, so the
/// card is not moved until one is chosen. Cancelling leaves it where it was.
struct GitHubDuplicatePicker: View {
    let taskID: String
    let tasks: [TodoTask]
    let ties: [String: GithubCard]
    let choose: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let own = tasks.first { $0.id == taskID }
        let candidates = GitHubBoardRules.originals(for: taskID, tasks: tasks, ties: ties, matching: query)
        VStack(alignment: .leading, spacing: 12) {
            Text("Which issue does this duplicate?").font(.title3.bold())
            Text(own.map { $0.title.isEmpty ? "Untitled" : $0.title } ?? "").foregroundStyle(.secondary).lineLimit(2)
            TextField("A number, or words from the title", text: $query)
                .textFieldStyle(.roundedBorder)
            List(candidates, id: \.id) { task in
                Button {
                    choose(task.id)
                    dismiss()
                } label: {
                    HStack {
                        Text(ties[task.id].map { "#\($0.number)" } ?? "").foregroundStyle(.secondary)
                        Text(task.title.isEmpty ? "Untitled" : task.title).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .frame(minHeight: 180)
            .overlay {
                if candidates.isEmpty {
                    Text("No other issue of this repository matches.").foregroundStyle(.secondary)
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}

/// How to connect, in place of the board's columns: the two steps GitHub
/// asks for, and where each stands.
struct GitHubConnectView: View {
    @Environment(AppModel.self) private var model

    private var github: GitHubModel { model.github }

    var body: some View {
        // It scrolls when its pane is short, and never asks for a taller
        // window. Text that had to show in full at a pane's narrowest would
        // ask for one thousands of points high.
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Connect Heracles to GitHub").font(.title2.bold())
                Text(
                    "Your issues become cards on this board. Heracles asks GitHub for issues and nothing else, and GitHub's own pages for signing in open in your browser."
                )
                .foregroundStyle(.secondary)
                step(1, "Sign in") { signIn }
                step(2, "Choose which repositories Heracles may see") { repositories }
            }
            .padding(32)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func step(_ number: Int, _ title: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(.title3.bold()).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                content()
            }
        }
    }

    @ViewBuilder private var signIn: some View {
        switch github.connection {
        case .unavailable(let why):
            Text(why).foregroundStyle(.secondary)
        case .signedOut(let why):
            if let why {
                Text(why).foregroundStyle(.secondary)
            }
            Button("Connect to GitHub") { github.connect() }
        case .askingForCode:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Asking GitHub for a code…")
                Button("Cancel") { github.cancelSignIn() }
            }
        case .waitingForCode(let code):
            HStack(spacing: 12) {
                Text("Your code:")
                Text(code.userCode).font(.title3.monospaced().bold()).textSelection(.enabled)
                Button("Copy Code and Open GitHub") { github.copyCodeAndOpenGitHub() }
                    .keyboardShortcut(.defaultAction)
            }
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Waiting for you to type it on GitHub…").foregroundStyle(.secondary)
                Button("Cancel") { github.cancelSignIn() }
            }
            Text("Type this code only if you asked for it here, in Heracles.")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .connected(let login):
            Label("Signed in as @\(login)", systemImage: "checkmark.circle")
        }
    }

    @ViewBuilder private var repositories: some View {
        if github.isConnected {
            if github.isLooking {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Looking at GitHub…")
                }
            } else {
                Text("Heracles cannot see any repositories yet.").foregroundStyle(.secondary)
                if let problem = github.lookProblem {
                    Text(problem).font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Choose on GitHub…") { github.chooseRepositories() }
                    Button("Look Again") { Task { await github.look(force: true) } }
                }
            }
        } else {
            Text("Once you are signed in.").foregroundStyle(.secondary)
        }
    }
}
