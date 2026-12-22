import HeraclesCore
import SwiftUI

/// One note in a pane: its icon and title, then its content. A todo list
/// shows its board, the GitHub board shows its own, a PDF shows its pages,
/// and every other kind shows the editor.
struct NoteDetailView: View {
    @Environment(AppModel.self) private var model
    let note: Note
    let workspace: Workspace
    let leafID: String
    /// The title being shown, and what it showed when the caret came.
    @State private var title = FieldText("")
    /// Goes up each time the title is left for the note's text.
    @State private var intoTheNote = 0
    @FocusState private var titleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    workspace.chooseIcon(for: note.id, in: leafID)
                } label: {
                    if let icon = note.icon, !icon.isEmpty {
                        Text(icon).font(.largeTitle)
                    } else {
                        Image(systemName: "face.smiling").font(.title2).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
                .disabled(note.trashed)
                .help("Choose an icon")
                .accessibilityLabel("Icon")
                .popover(isPresented: choosingIcon, arrowEdge: .bottom) {
                    EmojiPanel(purpose: .noteIcon, current: note.icon, canRemove: note.icon?.isEmpty == false) { icon in
                        model.setIcon(note.id, to: icon)
                        workspace.iconPanel = nil
                    }
                    .frame(width: EmojiPickerController.size.width, height: EmojiPickerController.size.height)
                }
                TextField("Untitled", text: Binding(get: { title.shown }, set: { title.type($0) }))
                    .textFieldStyle(.plain)
                    .font(.largeTitle.bold())
                    .focused($titleFocused)
                    .disabled(note.trashed)
                    // From the title, on into the note.
                    .onSubmit {
                        write(title.write())
                        intoTheNote += 1
                    }
                    .onKeyPress(.downArrow) {
                        write(title.write())
                        intoTheNote += 1
                        return .handled
                    }
            }
            // A page's title sits over the editor's text column, which is
            // centered once the pane is wider than a comfortable line.
            .frame(maxWidth: isWide ? .infinity : EditorTheme.contentWidth, alignment: .leading)
            .padding(.horizontal, isWide ? 32 : EditorTheme.gutter)
            .frame(maxWidth: .infinity)
            .padding(.top, 20)
            .padding(.bottom, 4)

            if note.kind == .todoList {
                BoardView(todoList: note)
            } else if note.kind == .githubBoard {
                GitHubBoardView(board: note)
            } else if note.kind == .pdf {
                PDFNoteView(note: note, workspace: workspace, leafID: leafID)
            } else if note.kind == .whiteboard {
                WhiteboardNoteView(note: note, workspace: workspace, leafID: leafID)
            } else if note.kind == .mindMap {
                MindMapNoteView(note: note, workspace: workspace, leafID: leafID)
            } else {
                NoteEditor(
                    noteID: note.id, editable: !note.trashed,
                    change: model.documentChange(for: note.id), model: model,
                    reveal: workspace.blockToReveal(in: note.id),
                    onRevealed: { workspace.didReveal(in: note.id) },
                    focusRequest: intoTheNote,
                    onFocus: { workspace.tree.focus(leafID) },
                    onTableContext: { context in
                        // The menu bar is about the pane with the keyboard.
                        if workspace.tree.focusedLeafID == leafID, workspace.tableContext != context {
                            workspace.tableContext = context
                        }
                    })
            }
        }
        .onAppear { title = FieldText(note.title) }
        .onChange(of: note.id) {
            title = FieldText(note.title)
            if titleFocused { title.focus() }
            // The panel was for the note this pane showed before.
            if workspace.iconPanel?.leafID == leafID { workspace.iconPanel = nil }
        }
        // Renamed elsewhere: an untouched title follows, even with the
        // caret in it. What is being typed is not replaced.
        .onChange(of: note.title) { title.stored(note.title) }
        .onChange(of: titleFocused) {
            if titleFocused {
                title.focus()
                workspace.tree.focus(leafID)
            } else {
                write(title.blur())
            }
        }
    }

    /// True while the panel of emoji is up for this note's icon in this
    /// pane. The window's workspace holds it, so that one thing asks for
    /// the panel whoever wants it.
    private var choosingIcon: Binding<Bool> {
        Binding(
            get: { workspace.iconPanel == Workspace.IconPanel(leafID: leafID, noteID: note.id) },
            set: { shown in
                if !shown, workspace.iconPanel?.leafID == leafID { workspace.iconPanel = nil }
            })
    }

    /// Rename the note, when the person changed its title.
    private func write(_ typed: String?) {
        if let typed { model.rename(note.id, to: typed) }
    }

    /// A board is as wide as its pane, and so are a PDF, a whiteboard and a
    /// mind map.
    /// A page keeps to a line's width.
    private var isWide: Bool { note.kind != .page && note.kind != .section && note.kind != .notebook }
}
