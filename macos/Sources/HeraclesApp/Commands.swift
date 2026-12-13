import AppKit
import HeraclesCore
import SwiftUI

extension FocusedValues {
    /// The workspace of the window in front, for the menu bar to act on.
    @Entry var workspace: Workspace?
}

/// The menu bar. Every item acts on the window in front.
struct HeraclesCommands: Commands {
    @FocusedValue(\.workspace) private var workspace
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            UpdateMenuItems()
        }
        CommandGroup(replacing: .newItem) {
            Button("New Page") { workspace?.createNote(.page) }
                .keyboardShortcut("n")
            Button("New Section") { workspace?.createNote(.section) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("New To-Do List") { workspace?.createNote(.todoList) }
                .keyboardShortcut("t", modifiers: [.command, .shift])
            Button("New Whiteboard") { workspace?.createNote(.whiteboard) }
            Button("New Notebook") { workspace?.createNote(.notebook) }
            Divider()
            // The library's one GitHub board: opened, and made the first time.
            Button("GitHub Issues") { workspace?.openGitHubBoard() }
                .disabled(workspace == nil)
            Divider()
            // Another window on the same library. ⌘N is New Page.
            Button("New Window") { openWindow(id: HeraclesApp.mainWindowID) }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Divider()
            Button("Quick Open…") { workspace?.isSwitcherShown = true }
                .keyboardShortcut("k")
            Divider()
            Button("Close Tab") {
                // In a window that has no tabs, a task's for one, the
                // same key closes the window.
                if let workspace { workspace.closeActiveTab() } else { NSApp.keyWindow?.performClose(nil) }
            }
            .keyboardShortcut("w")
        }
        CommandGroup(replacing: .importExport) {
            Button("Import…") { workspace?.chooseFilesToImport() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            // Not for a PDF that forbids its text being copied.
            Button("Export as Markdown…") { workspace?.chooseExportDestination() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(workspace?.canExportMarkdown != true)
            // The file itself, as it came in.
            Button("Export PDF…") { workspace?.choosePDFExportDestination() }
                .disabled(workspace?.activeNote?.kind != .pdf)
            // A board as it looks, with everything on it.
            Button("Export Whiteboard as PDF…") { workspace?.send(.exportPDF) }
                .disabled(workspace?.whiteboardState?.can.contains("exportPDF") != true)
            Button("Export Whiteboard as PNG…") { workspace?.send(.exportPNG) }
                .disabled(workspace?.whiteboardState?.can.contains("exportPNG") != true)
        }
        CommandGroup(after: .textEditing) {
            Button("Find in PDF…") { workspace?.findInPDF() }
                .keyboardShortcut("f")
                .disabled(workspace?.activeNote?.kind != .pdf)
        }
        CommandMenu("Note") {
            Group {
                Button(workspace?.activeNote?.favorited == true ? "Remove from Favorites" : "Add to Favorites") {
                    workspace?.toggleFavoriteActive()
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                // Command-D, except while a whiteboard has the keyboard: there
                // it duplicates what is selected on the board, from the
                // Whiteboard menu, and this copies the whole note by a
                // choice from the menu only.
                Button("Duplicate") { workspace?.duplicateActive() }
                    .keyboardShortcut(Self.duplicatesTheNote(with: workspace?.whiteboardState) ? KeyboardShortcut("d") : nil)
                    .disabled(workspace?.activeNote?.kind == .githubBoard)
                Button("Copy Link") { workspace?.copyLinkToActive() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                // An ordinary page, to edit, beside the PDF it is the text of.
                Button("Make a Page of Its Text") { workspace?.makePageOfActivePDF() }
                    .disabled(workspace?.canMakePageOfActivePDF != true)
                Divider()
                // No shortcut: ⌘⌫ is "delete to the start of the line" while typing.
                Button("Move to Trash") { workspace?.trashActive() }
            }
            .disabled(workspace?.activeNote == nil)
        }
        CommandMenu("Format") {
            Button("Bold") { format(.mark(.bold)) }
                .keyboardShortcut("b")
            Button("Italic") { format(.mark(.italic)) }
                .keyboardShortcut("i")
            Button("Underline") { format(.mark(.underline)) }
                .keyboardShortcut("u")
            Button("Strikethrough") { format(.mark(.strike)) }
                .keyboardShortcut("x", modifiers: [.command, .shift])
            Button("Code") { format(.mark(.code)) }
                .keyboardShortcut("e")
            // Command-K, while text is selected. Otherwise it is Quick Open.
            Button("Link…") { format(.link) }
            // The app's own panel, with every emoji. The system's is in Edit.
            Button("Emoji…") { format(.emoji) }
            Divider()
            Button("Text") { format(.block(.paragraph)) }
                .keyboardShortcut("0", modifiers: [.command, .option])
            Button("Heading 1") { format(.block(.heading(1))) }
                .keyboardShortcut("1", modifiers: [.command, .option])
            Button("Heading 2") { format(.block(.heading(2))) }
                .keyboardShortcut("2", modifiers: [.command, .option])
            Button("Heading 3") { format(.block(.heading(3))) }
                .keyboardShortcut("3", modifiers: [.command, .option])
            Divider()
            Button("Bullet List") { format(.block(.bullet)) }
                .keyboardShortcut("8", modifiers: [.command, .shift])
            Button("Numbered List") { format(.block(.numbered)) }
                .keyboardShortcut("7", modifiers: [.command, .shift])
            Button("Task List") { format(.block(.todo)) }
                .keyboardShortcut("9", modifiers: [.command, .shift])
            Divider()
            Button("Quote") { format(.block(.quote)) }
            Button("Callout") { format(.block(.callout)) }
            Button("Toggle") { format(.block(.toggle)) }
            Button("Code Block") { format(.block(.code)) }
            Button("Divider") { format(.block(.divider)) }
            Divider()
            Menu("Table") { tableItems(BlockEditorController.tableMenu) }
        }
        CommandMenu("Whiteboard") { boardItems(workspace?.whiteboardState) }
        CommandGroup(after: .sidebar) {
            // A whiteboard's zoom.
            Button("Zoom In") { workspace?.send(.zoomIn) }
                .keyboardShortcut("=")
                .disabled(workspace?.whiteboardState == nil)
            Button("Zoom Out") { workspace?.send(.zoomOut) }
                .keyboardShortcut("-")
                .disabled(workspace?.whiteboardState == nil)
            Button("Actual Size") { workspace?.send(.actualSize) }
                .keyboardShortcut("0")
                .disabled(workspace?.whiteboardState == nil)
            Button("Zoom to Fit") { workspace?.send(.zoomToFit) }
                .keyboardShortcut("9")
                .disabled(workspace?.whiteboardState == nil)
            Divider()
            Button("Split Right") { workspace?.splitFocused(.right) }
                .keyboardShortcut("\\")
            Button("Split Down") { workspace?.splitFocused(.down) }
                .keyboardShortcut("\\", modifiers: [.command, .shift])
            Divider()
        }
    }
}

extension HeraclesCommands {
    /// The tools of a whiteboard, as its menu lists them.
    static let boardTools: [(title: String, tool: BoardTool)] = BoardTool.all.map { ($0.title, $0) }

    /// Whether Command-D is the note's: everywhere but with a whiteboard
    /// in the pane that has the keyboard.
    static func duplicatesTheNote(with board: WhiteboardState?) -> Bool {
        board == nil
    }

    /// The Whiteboard menu. Its items act on the board in the pane with
    /// the keyboard, and are greyed out when that pane shows none.
    @ViewBuilder
    func boardItems(_ state: WhiteboardState?) -> some View {
        let can = { (command: BoardCommand) in state?.can.contains(command.name) ?? false }
        ForEach(Self.boardTools, id: \.title) { entry in
            Toggle(entry.title, isOn: Binding(get: { state?.tool == entry.tool }, set: { _ in workspace?.send(.tool(entry.tool)) }))
                .disabled(!can(.tool(entry.tool)))
        }
        Divider()
        Button("Duplicate") { workspace?.send(.duplicate) }
            .keyboardShortcut(Self.duplicatesTheNote(with: state) ? nil : KeyboardShortcut("d"))
            .disabled(!can(.duplicate))
        Button("Group") { workspace?.send(.group) }
            .keyboardShortcut("g")
            .disabled(!can(.group))
        Button("Ungroup") { workspace?.send(.ungroup) }
            .keyboardShortcut("g", modifiers: [.command, .shift])
            .disabled(!can(.ungroup))
        Divider()
        Button("Bring to Front") { workspace?.send(.bringToFront) }
            .disabled(!can(.bringToFront))
        Button("Send to Back") { workspace?.send(.sendToBack) }
            .disabled(!can(.sendToBack))
        Divider()
        Menu("Colour") {
            ForEach(BoardColor.allCases, id: \.self) { color in
                Button(color.title) { workspace?.send(.color(color)) }
            }
            Divider()
            Button("None") { workspace?.send(.color(nil)) }
                .disabled(!can(.color(nil)))
        }
        .disabled(!can(.color(.gray)))
        Menu("Arrowheads") {
            Button("At the End") { workspace?.send(.heads(.end)) }
            Button("At Both Ends") { workspace?.send(.heads(.both)) }
            Button("None") { workspace?.send(.heads(BoardHeads.none)) }
        }
        .disabled(!can(.heads(.end)))
    }

    /// The table menu, as the editor lists it. Its items act on the table
    /// the caret is in, and are greyed out when it is in none. Insert Table
    /// is the other way about.
    @ViewBuilder
    func tableItems(_ entries: [TableMenuEntry]) -> some View {
        let context = workspace?.tableContext
        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
            if entry.isSeparator {
                Divider()
            } else if let command = entry.command {
                if let isOn = Self.isOn(command, in: context) {
                    Toggle(entry.title, isOn: Binding(get: { isOn }, set: { _ in format(.table(command)) }))
                        .disabled(context == nil)
                } else {
                    Button(entry.title) { format(.table(command)) }
                        .disabled(command == .insertTable ? context != nil : context == nil)
                }
            } else {
                Menu(entry.title) { AnyView(tableItems(entry.children)) }
                    .disabled(context == nil)
            }
        }
    }

    /// Whether an item that can be ticked is, or `nil` for one that cannot.
    static func isOn(_ command: TableCommand, in context: TableContext?) -> Bool? {
        switch command {
        case .headerRow: context?.headerRow ?? false
        case .headerColumn: context?.headerColumn ?? false
        case .align(let align): (context?.align ?? .left) == align && context != nil
        default: nil
        }
    }
}

/// Send a formatting command to whichever editor has the keyboard. It
/// travels the way menu commands do on the Mac, to the view being typed in,
/// so it lands in the right pane of the right window without being told.
@MainActor
private func format(_ format: EditorFormat) {
    NSApp.sendAction(#selector(BlockTextView.applyEditorFormat(_:)), to: nil, from: FormatRequest(format))
}
