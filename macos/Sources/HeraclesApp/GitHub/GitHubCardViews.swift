import HeraclesCore
import SwiftUI

/// What is on GitHub about a card, in the card's window: which issue it
/// is and its status, then its description, labels and comments. Each
/// change is sent to GitHub as that one change, and shown here once GitHub
/// has answered.
struct GitHubPublicFields: View {
    @Environment(AppModel.self) private var model
    let task: TodoTask
    let card: GithubCard
    /// The board's columns, for the status menu.
    let columns: [TaskColumn]
    let comments: [GithubComment]
    @State private var duplicating: DuplicateChoice?

    private var github: GitHubModel { model.github }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            whichIssue
            if card.gone {
                Label(
                    "This issue is no longer on GitHub. What is only in Heracles is kept, and the card can be removed.",
                    systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            heading("On GitHub")
            GitHubDescription(task: task, card: card)
            GitHubLabels(task: task, card: card)
            GitHubComments(task: task, card: card, comments: comments)
            heading("Only in Heracles")
        }
        .sheet(item: $duplicating) { choice in
            let tasks = model.tasks(of: task.todoListId)
            let cards = (try? model.store.githubCards()) ?? []
            GitHubDuplicatePicker(
                taskID: choice.id, tasks: tasks,
                ties: Dictionary(cards.map { ($0.taskId, $0) }, uniquingKeysWith: { first, _ in first })
            ) { original in
                Task { await github.move(choice.id, to: .duplicate, duplicateOf: original) }
            }
        }
    }

    private func heading(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Divider()
        }
    }

    /// Which issue this is, a way to it on GitHub, and its status.
    private var whichIssue: some View {
        let roles = (try? model.store.githubBoardColumns()) ?? []
        let repo = (try? model.store.githubRepos())?.first { $0.id == card.repoId }
        let current = roles.first { $0.columnId == task.columnId }?.role
        let waiting = github.pending[task.id]
        return HStack(spacing: 10) {
            Text(repo.map { "\($0.owner)/\($0.name) #\(card.number)" } ?? "#\(card.number)")
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if let url = URL(string: card.url) {
                Button("Open on GitHub", systemImage: "arrow.up.forward.square") { github.open(url) }
                    .buttonStyle(.link)
            }
            Spacer(minLength: 0)
            if waiting != nil { ProgressView().controlSize(.small) }
            // The status is the column, and changing it here is dragging the card.
            Menu(name(of: waiting ?? current, roles)) {
                ForEach(roles, id: \.columnId) { column in
                    Button(name(of: column.role, roles)) { move(to: column.role, from: current) }
                        .disabled(column.role == current)
                }
            }
            .fixedSize()
            .disabled(card.gone || waiting != nil)
            .accessibilityLabel("Status")
        }
    }

    private func name(of role: GithubColumn?, _ roles: [GithubBoardColumn]) -> String {
        let id = roles.first { $0.role == role }?.columnId
        return columns.first { $0.id == id }?.name ?? "Status"
    }

    private func move(to role: GithubColumn, from current: GithubColumn?) {
        if role == .duplicate, current != .duplicate {
            duplicating = DuplicateChoice(id: task.id, before: nil)
        } else {
            Task { await github.move(task.id, to: role) }
        }
    }
}

/// An issue's description. What is typed is a draft, kept on the Mac, and
/// goes to GitHub only when it is sent: nothing half-written goes public,
/// and nothing typed is lost with no connection or when the app quits.
private struct GitHubDescription: View {
    @Environment(AppModel.self) private var model
    let task: TodoTask
    let card: GithubCard
    @State private var text = ""
    @State private var sending = false
    @State private var keeping: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Description").font(.headline)
                Spacer(minLength: 0)
                if card.draft != nil {
                    Text("Draft, not on GitHub yet").font(.caption).foregroundStyle(.secondary)
                    Button("Discard") { discard() }
                    Button("Send to GitHub") { send() }.disabled(sending || card.gone)
                }
            }
            if card.draft != nil, card.bodyChangedSinceDraft {
                Text("The description changed on GitHub after you began. Sending replaces what is there now.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextEditor(text: $text)
                .font(.body)
                .frame(minHeight: 90)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                .disabled(card.gone)
        }
        .onAppear { text = card.draft ?? card.body }
        .onDisappear { keep() }
        .onChange(of: text) { keepSoon() }
        .onChange(of: focused) { if !focused { keep() } }
        // Changed from elsewhere, by GitHub or another window: what is
        // stored is shown, unless this field is being typed in.
        .onChange(of: card.draft) { if !focused { text = card.draft ?? card.body } }
        .onChange(of: card.body) { if !focused, card.draft == nil { text = card.body } }
    }

    /// The draft is kept once typing pauses, not on every key.
    private func keepSoon() {
        keeping?.cancel()
        keeping = Task {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { keep() }
        }
    }

    private func keep() {
        keeping?.cancel()
        // Text equal to the description as GitHub has it is no draft.
        if text != (card.draft ?? card.body) { model.github.setDraft(task.id, text) }
    }

    private func discard() {
        keeping?.cancel()
        model.github.setDraft(task.id, nil)
        text = card.body
    }

    private func send() {
        keep()
        sending = true
        Task {
            // Refused, or with no connection, the draft stays as it is.
            _ = await model.github.sendDescription(task.id)
            sending = false
        }
    }
}

/// An issue's labels: taken off one at a time, and added from the ones its
/// repository has.
private struct GitHubLabels: View {
    @Environment(AppModel.self) private var model
    let task: TodoTask
    let card: GithubCard
    @State private var known: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Labels").font(.headline)
            FlowRow {
                ForEach(task.labels, id: \.self) { label in
                    HStack(spacing: 4) {
                        Text(label)
                        Button {
                            Task { await model.github.removeLabel(task.id, label) }
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Remove")
                        .disabled(card.gone)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                }
                Menu("Add a label") {
                    let unused = known.filter { !task.labels.contains($0) }
                    ForEach(unused, id: \.self) { label in
                        Button(label) { Task { await model.github.addLabel(task.id, label) } }
                    }
                    if unused.isEmpty {
                        Text(known.isEmpty ? "The repository's labels could not be fetched" : "Every label is on it already")
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(card.gone)
            }
        }
        // The repository's own labels, asked for once.
        .task(id: card.repoId) { known = await model.github.labels(of: card.repoId) }
    }
}

/// An issue's comments, as GitHub has them, oldest first. Adding one posts
/// it as the person. Their own can be edited and deleted.
private struct GitHubComments: View {
    @Environment(AppModel.self) private var model
    let task: TodoTask
    let card: GithubCard
    let comments: [GithubComment]
    @State private var newComment = ""
    @State private var posting = false
    @State private var editing: GithubComment?
    @State private var editedBody = ""

    var body: some View {
        let me = model.github.accountID
        VStack(alignment: .leading, spacing: 6) {
            Text("Comments").font(.headline)
            ForEach(comments, id: \.id) { comment in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("@\(comment.author)").font(.caption.weight(.semibold))
                        Text(TaskDates.date(from: comment.createdAt)?.formatted(date: .abbreviated, time: .shortened) ?? "")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    // The text GitHub stores, as text: nothing in it is drawn, fetched or followed.
                    Text(verbatim: comment.body).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contextMenu {
                    if me != nil, comment.authorId == me, !card.gone {
                        Button("Edit…") {
                            editedBody = comment.body
                            editing = comment
                        }
                        Button("Delete", role: .destructive) { Task { await model.github.deleteComment(comment.id) } }
                    }
                }
            }
            TextField("Add a comment", text: $newComment, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .disabled(posting || card.gone)
                .onSubmit { post() }
        }
        .alert("Edit comment", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }), presenting: editing) { comment in
            TextField("Comment", text: $editedBody)
            Button("Save") { Task { await model.github.editComment(comment.id, editedBody) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func post() {
        let text = newComment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        posting = true
        Task {
            // What was typed is cleared only once GitHub has taken it.
            if await model.github.addComment(task.id, text) { newComment = "" }
            posting = false
        }
    }
}
