import HeraclesCore
import SwiftUI

/// A todo list as a board: columns of cards. Drag a card to another column,
/// or onto a card to land in front of it. A card opens as a task, in a
/// window of its own.
struct BoardView: View {
    @Environment(AppModel.self) private var model
    let todoList: Note
    @State private var columns: [TaskColumn] = []
    @State private var tasks: [TodoTask] = []
    @State private var newColumn = ""

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(columns, id: \.id) { column in
                    BoardColumnView(
                        column: column,
                        cards: tasks.filter { $0.columnId == column.id },
                        tasks: tasks,
                        columnIDs: columns.map(\.id),
                        subtaskCounts: subtaskCounts,
                        canChange: !todoList.trashed,
                        open: { model.taskToShow = TaskWindowID(todoListID: todoList.id, taskID: $0) })
                }
                if !todoList.trashed {
                    TextField("New column", text: $newColumn)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 160)
                        .onSubmit {
                            model.addColumn(to: todoList.id, named: newColumn)
                            newColumn = ""
                        }
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .disabled(todoList.trashed)
        // Reloads on first showing, when another list is shown, and whenever
        // the change feed says this board changed, in any window.
        .task(id: BoardState(id: todoList.id, version: model.boardVersion(for: todoList.id))) {
            columns = model.columns(of: todoList.id)
            tasks = model.tasks(of: todoList.id)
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

private struct BoardState: Hashable {
    let id: String
    let version: Int
}

private struct BoardColumnView: View {
    @Environment(AppModel.self) private var model
    let column: TaskColumn
    let cards: [TodoTask]
    /// Every task of the board, to tell a card of this board from other
    /// text that is let go over it.
    let tasks: [TodoTask]
    /// The board's columns in order, to know which way this one can move.
    let columnIDs: [String]
    let subtaskCounts: [String: (done: Int, total: Int)]
    /// False for a list in the trash, which is shown and cannot be changed.
    let canChange: Bool
    let open: (String) -> Void
    /// The column's name, and what it showed when the caret came.
    @State private var name = FieldText("")
    @State private var newCard = ""
    @State private var isTargeted = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                // A column is renamed where its name is.
                TextField("Column name", text: Binding(get: { name.shown }, set: { name.type($0) }))
                    .textFieldStyle(.plain)
                    .font(.headline)
                    .focused($nameFocused)
                    .onSubmit { commitName(name.write()) }
                    .accessibilityLabel("Column name")
                Text("\(cards.count)").foregroundStyle(.secondary)
                Menu {
                    columnActions
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Column actions")
                .accessibilityLabel("Column actions")
            }
            .contextMenu { columnActions }
            ForEach(cards, id: \.id) { card in
                BoardCardView(card: card, subtasks: subtaskCounts[card.id], open: { open(card.id) })
                    .onTapGesture { open(card.id) }
                    .draggable(CardDrag(taskID: card.id).text)
                    .dropDestination(for: String.self) { items, _ in
                        guard let id = BoardRules.card(in: items, of: tasks, droppedOn: card.id) else { return false }
                        model.moveCard(id, to: column.id, before: card.id)
                        return true
                    }
            }
            TextField("Add a card", text: $newCard)
                .textFieldStyle(.plain)
                .onSubmit {
                    let title = newCard.trimmingCharacters(in: .whitespaces)
                    if !title.isEmpty { model.addCard(to: column.todoListId, column: column.id, titled: title) }
                    newCard = ""
                }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 260, alignment: .topLeading)
        .frame(minHeight: 120)
        .background(.quaternary.opacity(isTargeted ? 0.9 : 0.5), in: RoundedRectangle(cornerRadius: 10))
        .dropDestination(for: String.self) { items, _ in
            guard let id = BoardRules.card(in: items, of: tasks) else { return false }
            model.moveCard(id, to: column.id)
            return true
        } isTargeted: {
            isTargeted = $0
        }
        .onAppear { name = FieldText(column.name) }
        // Renamed in another window, on another Mac, or by the core: an
        // untouched name follows, even with the caret in it. What is being
        // typed is not replaced by what is stored.
        .onChange(of: column.name) { name.stored(column.name) }
        .onChange(of: nameFocused) {
            if nameFocused {
                name.focus()
            } else {
                commitName(name.blur())
            }
        }
    }

    /// What can be done with the column: from its button, and from a
    /// right-click on its heading.
    @ViewBuilder private var columnActions: some View {
        if canChange {
            Button("Move Left") { model.moveColumn(column.id, in: column.todoListId, by: -1) }
                .disabled(BoardRules.order(of: columnIDs, moving: column.id, by: -1) == nil)
            Button("Move Right") { model.moveColumn(column.id, in: column.todoListId, by: 1) }
                .disabled(BoardRules.order(of: columnIDs, moving: column.id, by: 1) == nil)
            Divider()
            Button("Delete Column", role: .destructive) { model.deleteColumn(column.id) }
        }
    }

    /// Rename the column, when the person changed its name.
    private func commitName(_ typed: String?) {
        guard canChange else { return }
        if let typed, let renamed = BoardRules.columnName(typed: typed, stored: column.name) {
            model.renameColumn(column.id, to: renamed)
            name.stored(renamed)
        } else {
            // Nothing was left of it, or it is as it was: the stored name shows.
            name.stored(column.name)
        }
    }
}

private struct BoardCardView: View {
    @Environment(AppModel.self) private var model
    let card: TodoTask
    let subtasks: (done: Int, total: Int)?
    let open: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Toggle("Done", isOn: Binding(get: { card.completed }, set: { model.setCompleted(card.id, $0) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
            VStack(alignment: .leading, spacing: 4) {
                Text(card.title.isEmpty ? "Untitled" : card.title)
                    .strikethrough(card.completed)
                    .foregroundStyle(card.completed ? .secondary : .primary)
                HStack(spacing: 8) {
                    // The short facts keep their width. Labels give way first.
                    Group {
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
                    .fixedSize()
                    ForEach(card.labels, id: \.self) { label in
                        Text(label)
                    }
                }
                .lineLimit(1)
                .font(.caption)
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
        .contextMenu {
            Button("Open") { open() }
            Button("Delete Card", role: .destructive) { model.deleteTask(card.id) }
        }
    }
}
