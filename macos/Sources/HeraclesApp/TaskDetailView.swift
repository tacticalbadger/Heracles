import HeraclesCore
import SwiftUI

/// Everything about one task, in a window of its own: its text, dates,
/// labels and reminders, its subtasks, and the comments on it. Opening a
/// subtask shows that subtask in the same window, with a way back.
///
/// The window is not modal: the board stays in reach behind it, and each
/// task that is opened has a window of its own.
struct TaskDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let todoListID: String
    /// The task shown, and the way down to it from the task the window
    /// was opened on.
    @State private var path: TaskPath
    @State private var tasks: [TodoTask] = []
    @State private var columns: [TaskColumn] = []
    @State private var comments: [TaskComment] = []
    /// What ties the task shown to an issue, if it is an issue's card on
    /// the GitHub board, and the issue's comments as GitHub has them.
    @State private var card: GithubCard?
    @State private var issueComments: [GithubComment] = []
    /// The card GitHub is being looked at for while this window is open.
    @State private var watching: String?

    init(todoListID: String, rootTaskID: String) {
        self.todoListID = todoListID
        _path = State(initialValue: TaskPath(root: rootTaskID))
    }

    private var taskID: String { path.shown }
    private var task: TodoTask? { tasks.first { $0.id == taskID } }

    /// False once the list is in the trash or has been deleted. Its tasks
    /// cannot be changed then, and the window closes.
    private var listIsOpen: Bool { model.library.note(todoListID)?.trashed == false }

    /// On the GitHub board a subtask stays a subtask, and a card is an issue.
    private var onGitHubBoard: Bool { model.library.note(todoListID)?.kind == .githubBoard }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let task {
                ScrollView {
                    TaskFields(
                        task: task, subtasks: tasks.filter { $0.parentTaskId == task.id }, columns: columns,
                        comments: comments, card: card, issueComments: issueComments, onGitHubBoard: onGitHubBoard
                    ) {
                        path.down.append($0)
                    }
                    .padding(20)
                    // A different task gets fresh fields, not the last one's drafts.
                    .id(task.id)
                }
            } else {
                ContentUnavailableView("This task no longer exists", systemImage: "checklist")
            }
        }
        .frame(minWidth: 440, idealWidth: 560, minHeight: 360, idealHeight: 640)
        .navigationTitle(task.map { $0.title.isEmpty ? "Untitled" : $0.title } ?? "Task")
        // Reloads when another task is shown and whenever the board changes,
        // in this window or any other.
        .task(id: Reload(task: taskID, version: model.boardVersion(for: todoListID), listIsOpen: listIsOpen)) {
            guard listIsOpen else {
                dismiss()
                return
            }
            tasks = model.tasks(of: todoListID)
            columns = model.columns(of: todoListID)
            // The task, or one it was reached through, may have been
            // deleted, and a subtask may have become a card of its own.
            guard let settled = path.settled(among: tasks) else {
                dismiss()
                return
            }
            if settled != path { path = settled }
            comments = model.comments(on: settled.shown)
            card = try? model.store.githubCard(taskId: settled.shown)
            issueComments = card == nil ? [] : (try? model.store.githubComments(taskId: settled.shown)) ?? []
            watch(settled.root)
        }
        .onDisappear {
            if let watching { model.github.cardWindowClosed(watching) }
            watching = nil
        }
    }

    /// While a card's window is open GitHub is looked at as if the board
    /// were showing, and the card's comments are fetched.
    private func watch(_ root: String) {
        guard watching != root else { return }
        if let watching { model.github.cardWindowClosed(watching) }
        watching = nil
        if (try? model.store.githubCard(taskId: root)) != nil {
            model.github.cardWindowOpened(root)
            watching = root
        }
    }

    private var header: some View {
        HStack {
            if !path.down.isEmpty {
                Button("Back", systemImage: "chevron.left") { path.down.removeLast() }
            }
            // The chain of tasks above this one.
            Text(
                path.above.compactMap { id in tasks.first { $0.id == id }.map { $0.title.isEmpty ? "Untitled" : $0.title } }
                    .joined(separator: " › ")
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            Spacer()
            if let task {
                if let card {
                    // An issue's card is not deleted: the issue is closed
                    // instead. Only once the issue has gone from GitHub can
                    // its card be taken off the board.
                    if card.gone {
                        Button("Remove Card", systemImage: "trash", role: .destructive) {
                            model.github.removeCard(task.id)
                            dismiss()
                        }
                    }
                } else {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        model.deleteTask(task.id)
                        if path.down.isEmpty { dismiss() } else { path.down.removeLast() }
                    }
                }
            }
            // Not "Done": a board's last column is called that.
            Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .padding(12)
    }

    private struct Reload: Hashable {
        let task: String
        let version: Int
        let listIsOpen: Bool
    }
}

/// The editable fields of one task. Each change is saved as it is made.
private struct TaskFields: View {
    @Environment(AppModel.self) private var model
    let task: TodoTask
    let subtasks: [TodoTask]
    let columns: [TaskColumn]
    let comments: [TaskComment]
    /// What ties the task to an issue, if it is an issue's card. Its title,
    /// its labels, its comments and whether it is closed are then GitHub's,
    /// and are changed by asking GitHub.
    let card: GithubCard?
    let issueComments: [GithubComment]
    let onGitHubBoard: Bool
    let openSubtask: (String) -> Void

    /// The task's text, and what each field showed when the caret came.
    @State private var title = FieldText("")
    @State private var notes = FieldText("")
    @State private var location = FieldText("")
    @State private var newLabel = ""
    @State private var newSubtask = ""
    @State private var newComment = ""
    @State private var newReminder = Date.now.addingTimeInterval(3600)
    @State private var editing: TaskComment?
    @State private var editedBody = ""
    @FocusState private var focus: Field?

    /// The fields whose text is kept until the keyboard leaves them.
    private enum Field: Hashable {
        case title, notes, location
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Toggle("Done", isOn: Binding(get: { task.completed }, set: { setCompleted($0) }))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .disabled(card?.gone == true)
                TextField("Task", text: Binding(get: { title.shown }, set: { title.type($0) }), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.title2.bold())
                    .focused($focus, equals: .title)
                    .onSubmit { save(title: title.write()) }
                    .disabled(card?.gone == true)
            }
            if let card {
                GitHubPublicFields(task: task, card: card, columns: columns, comments: issueComments)
            }
            section("Notes") {
                TextEditor(text: Binding(get: { notes.shown }, set: { notes.type($0) }))
                    .font(.body)
                    .frame(minHeight: 70)
                    .focused($focus, equals: .notes)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Priority").foregroundStyle(.secondary)
                    Picker("Priority", selection: Binding(get: { task.priority }, set: { model.updateTask(task.id, TaskPatch(priority: $0)) })) {
                        ForEach(UInt8(1)...4, id: \.self) { Text("P\($0)").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 200)
                }
                dateRow("Due", stored: task.dueDate) { day in
                    model.updateTask(task.id, TaskPatch(dueDate: .some(day.map { TaskDates.dueDate(on: $0) })))
                }
                dateRow("Deadline", stored: task.deadline) { day in
                    model.updateTask(task.id, TaskPatch(deadline: .some(day.map { TaskDates.deadline(on: $0) })))
                }
                GridRow {
                    Text("Location").foregroundStyle(.secondary)
                    TextField("None", text: Binding(get: { location.shown }, set: { location.type($0) }))
                        .textFieldStyle(.roundedBorder)
                        .focused($focus, equals: .location)
                        .onSubmit { saveLocation(location.write()) }
                }
                if task.parentTaskId != nil, !columns.isEmpty, !onGitHubBoard {
                    GridRow {
                        Text("Move").foregroundStyle(.secondary)
                        // A subtask can become a card of its own.
                        Menu("Make it a card in…") {
                            ForEach(columns, id: \.id) { column in
                                Button(column.name) { model.moveCard(task.id, to: column.id) }
                            }
                        }
                        .fixedSize()
                    }
                }
            }
            if card == nil {
                section("Labels") {
                    FlowRow {
                        ForEach(task.labels, id: \.self) { label in
                            chip(label) { model.updateTask(task.id, TaskPatch(labels: task.labels.filter { $0 != label })) }
                        }
                        TextField("Add a label", text: $newLabel)
                            .textFieldStyle(.plain)
                            .frame(width: 110)
                            .onSubmit(addLabel)
                    }
                }
            }
            section("Reminders") {
                ForEach(task.reminders, id: \.self) { reminder in
                    HStack {
                        Image(systemName: "bell")
                        Text(TaskDates.date(from: reminder)?.formatted(date: .abbreviated, time: .shortened) ?? reminder)
                        Spacer()
                        removeButton { model.updateTask(task.id, TaskPatch(reminders: task.reminders.filter { $0 != reminder })) }
                    }
                }
                HStack {
                    DatePicker("New reminder", selection: $newReminder).labelsHidden()
                    Button("Add") {
                        let stored = TaskDates.string(from: newReminder)
                        if !task.reminders.contains(stored) {
                            model.updateTask(task.id, TaskPatch(reminders: task.reminders + [stored]))
                        }
                    }
                }
            }
            section("Subtasks") {
                ForEach(subtasks, id: \.id) { subtask in
                    HStack {
                        Toggle("Done", isOn: Binding(get: { subtask.completed }, set: { model.setCompleted(subtask.id, $0) }))
                            .toggleStyle(.checkbox)
                            .labelsHidden()
                        Button {
                            openSubtask(subtask.id)
                        } label: {
                            Text(subtask.title.isEmpty ? "Untitled" : subtask.title)
                                .strikethrough(subtask.completed)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if let due = subtask.dueDate {
                            Text(TaskDates.label(for: due)).font(.caption).foregroundStyle(.secondary)
                        }
                        removeButton { model.deleteTask(subtask.id) }
                    }
                }
                TextField("Add a subtask", text: $newSubtask)
                    .textFieldStyle(.plain)
                    .onSubmit {
                        let text = newSubtask.trimmingCharacters(in: .whitespaces)
                        if !text.isEmpty { model.addSubtask(to: task, titled: text) }
                        newSubtask = ""
                    }
            }
            if card == nil {
                section("Comments") {
                    ForEach(comments, id: \.id) { comment in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(comment.body).textSelection(.enabled)
                            Text(TaskDates.date(from: comment.createdAt)?.formatted(date: .abbreviated, time: .shortened) ?? "")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contextMenu {
                            Button("Edit…") {
                                editedBody = comment.body
                                editing = comment
                            }
                            Button("Delete", role: .destructive) { model.deleteComment(comment.id) }
                        }
                    }
                    TextField("Add a comment", text: $newComment, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            let text = newComment.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !text.isEmpty { model.addComment(to: task.id, text) }
                            newComment = ""
                        }
                }
            }
        }
        .onAppear {
            title = FieldText(task.title)
            notes = FieldText(task.description)
            location = FieldText(task.location ?? "")
        }
        // Text is saved when the keyboard leaves it, when the window moves
        // on to another task, and when it closes. Only what the person
        // changed is written.
        .onDisappear {
            save(title: title.blur())
            saveNotes()
            saveLocation(location.blur())
        }
        .onChange(of: focus) { left, arrived in
            switch left {
            case .title: save(title: title.blur())
            case .notes: saveNotes()
            case .location: saveLocation(location.blur())
            case nil: break
            }
            switch arrived {
            case .title: title.focus()
            case .notes: notes.focus()
            case .location: location.focus()
            case nil: break
            }
        }
        .onChange(of: notes.shown) { saveNotesSoon() }
        // Changed from elsewhere: an untouched field follows what is
        // stored, even with the caret in it. What is being typed is kept.
        .onChange(of: task.title) { title.stored(task.title) }
        .onChange(of: task.description) { notes.stored(task.description) }
        .onChange(of: task.location) { location.stored(task.location ?? "") }
        .alert("Edit comment", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }), presenting: editing) { comment in
            TextField("Comment", text: $editedBody)
            Button("Save") { model.updateComment(comment.id, editedBody) }
            Button("Cancel", role: .cancel) {}
        }
    }

    @State private var notesSave: Task<Void, Never>?

    private func save(title: String?) {
        guard let title, title != task.title else { return }
        guard card != nil else {
            model.renameTask(task.id, to: title)
            return
        }
        // An issue's title is GitHub's to change. Refused, the field goes
        // back to what GitHub has.
        Task {
            if !(await model.github.setTitle(task.id, title)) { self.title.stored(task.title) }
        }
    }

    /// Ticking an issue's card closes the issue as completed, and
    /// unticking reopens it: a move to Done, or back to Backlog.
    private func setCompleted(_ completed: Bool) {
        guard card != nil else {
            model.setCompleted(task.id, completed)
            return
        }
        Task { await model.github.move(task.id, to: completed ? .done : .backlog) }
    }

    /// The keyboard left the notes, or the window is moving on.
    private func saveNotes() {
        notesSave?.cancel()
        writeNotes(notes.blur())
    }

    /// Notes are saved once typing pauses, not on every key.
    private func saveNotesSoon() {
        notesSave?.cancel()
        notesSave = Task {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { writeNotes(notes.write()) }
        }
    }

    private func writeNotes(_ typed: String?) {
        if let typed, typed != task.description { model.updateTask(task.id, TaskPatch(description: typed)) }
    }

    private func saveLocation(_ typed: String?) {
        guard let typed else { return }
        let trimmed = typed.trimmingCharacters(in: .whitespaces)
        if trimmed != (task.location ?? "") {
            model.updateTask(task.id, TaskPatch(location: .some(trimmed.isEmpty ? nil : trimmed)))
        }
    }

    private func addLabel() {
        let label = newLabel.trimmingCharacters(in: .whitespaces)
        if !label.isEmpty, !task.labels.contains(label) {
            model.updateTask(task.id, TaskPatch(labels: task.labels + [label]))
        }
        newLabel = ""
    }

    private func section(_ name: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.headline)
            content()
        }
    }

    /// A row for a date that may not be set: a date picker once it is, and
    /// a button to set it until then.
    private func dateRow(_ name: String, stored: String?, set: @escaping (Date?) -> Void) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary)
            HStack {
                if let date = stored.flatMap({ TaskDates.date(from: $0) }) {
                    DatePicker(name, selection: Binding(get: { date }, set: { set($0) }), displayedComponents: .date)
                        .labelsHidden()
                    removeButton { set(nil) }
                } else {
                    Button("Set a date") { set(.now) }
                }
            }
        }
    }

    private func chip(_ text: String, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Text(text)
            removeButton(remove)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(.quaternary, in: Capsule())
    }

    private func removeButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help("Remove")
    }
}

/// Lays its children out in a row, starting a new row when one is full.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(in: proposal.width ?? .infinity, subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(in: bounds.width, subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func rows(in width: CGFloat, _ subviews: Subviews) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat, height: CGFloat)] = []
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if let last = rows.last, last.width + spacing + size.width <= width {
                rows[rows.count - 1] = (last.items + [index], last.width + spacing + size.width, max(last.height, size.height))
            } else {
                rows.append(([index], size.width, size.height))
            }
        }
        return rows
    }
}
