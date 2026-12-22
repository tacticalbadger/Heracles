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
        // Worked out once each time the menus are: it asks the map about
        // every command there is.
        let mapState = workspace?.mindMapState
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
            Button("New Mind Map") { workspace?.createNote(.mindMap) }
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
            // Where the library is kept: on this Mac only, or in a folder.
            Button("Library Location…") { workspace?.isLibraryLocationShown = true }
            Divider()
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
            Button("Export Mind Map as PDF…") { workspace?.sendToMap(MapCommand.exportPDF) }
                .disabled(mapState?.can.contains(MapCommand.exportPDF.name) != true)
            Button("Export Mind Map as PNG…") { workspace?.sendToMap(MapCommand.exportPNG) }
                .disabled(mapState?.can.contains(MapCommand.exportPNG.name) != true)
            Button("Export Mind Map as OPML…") { workspace?.sendToMap(MapCommand.exportOPML) }
                .disabled(mapState?.can.contains(MapCommand.exportOPML.name) != true)
        }
        CommandGroup(after: .textEditing) {
            // Command-F, except while a mind map has the keyboard: there it
            // is Find in Mind Map's.
            Button("Find in PDF…") { workspace?.findInPDF() }
                .keyboardShortcut(Self.findsInTheMap(with: mapState) ? nil : KeyboardShortcut("f"))
                .disabled(workspace?.activeNote?.kind != .pdf)
            Button("Find in Mind Map…") { workspace?.sendToMap(MapCommand.find) }
                .keyboardShortcut(Self.findsInTheMap(with: mapState) ? KeyboardShortcut("f") : nil)
                .disabled(mapState?.can.contains(MapCommand.find.name) != true)
        }
        CommandMenu("Note") {
            Group {
                Button(workspace?.activeNote?.favorited == true ? "Remove from Favorites" : "Add to Favorites") {
                    workspace?.toggleFavoriteActive()
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                // Command-D, except while a whiteboard or a mind map has the
                // keyboard: there it duplicates what is selected, from the
                // Whiteboard or the Mind Map menu, and this copies the whole
                // note by a choice from the menu only.
                Button("Duplicate") { workspace?.duplicateActive() }
                    .keyboardShortcut(
                        Self.duplicatesTheNote(with: workspace?.whiteboardState, map: mapState)
                            ? KeyboardShortcut("d") : nil)
                    .disabled(workspace?.activeNote?.kind == .githubBoard)
                Button("Copy Link") { workspace?.copyLinkToActive() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                // An ordinary page, to edit, beside the PDF it is the text of.
                Button("Make a Page of Its Text") { workspace?.makePageOfActivePDF() }
                    .disabled(workspace?.canMakePageOfActivePDF != true)
                // A map beside a page, and a page beside a map, each made of
                // the other and opened.
                Button("Make a Mind Map of This Page") { workspace?.makeMindMapOfActivePage() }
                    .disabled(workspace?.canMakeMindMap(of: workspace?.activeNote) != true)
                Button("Make a Page of This Mind Map") { workspace?.makePageOfActiveMindMap() }
                    .disabled(workspace?.canMakePage(ofMindMap: workspace?.activeNote) != true)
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
        CommandMenu("Mind Map") { mapItems(mapState) }
        CommandGroup(after: .sidebar) {
            // A mind map's other view. Its key only while a map has the
            // keyboard, so that none is taken from anything else.
            Toggle("as Outline", isOn: Binding(get: { mapState?.isOutline ?? false }, set: { workspace?.sendToMap(MapCommand.outline($0)) }))
                .keyboardShortcut(mapState != nil ? KeyboardShortcut("o", modifiers: [.command, .shift]) : nil)
                .disabled(mapState?.can.contains(MapCommand.outline(!(mapState?.isOutline ?? false)).name) != true)
            // A whiteboard's zoom, or a mind map's, which its outline has not.
            Button("Zoom In") { workspace?.zoom(.zoomIn, .zoomIn) }
                .keyboardShortcut("=")
                .disabled(!canZoom(.zoomIn, mapState))
            Button("Zoom Out") { workspace?.zoom(.zoomOut, .zoomOut) }
                .keyboardShortcut("-")
                .disabled(!canZoom(.zoomOut, mapState))
            Button("Actual Size") { workspace?.zoom(.actualSize, .actualSize) }
                .keyboardShortcut("0")
                .disabled(!canZoom(.actualSize, mapState))
            Button("Zoom to Fit") { workspace?.zoom(.zoomToFit, .zoomToFit) }
                .keyboardShortcut("9")
                .disabled(!canZoom(.zoomToFit, mapState))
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
    /// or a mind map in the pane that has the keyboard.
    static func duplicatesTheNote(with board: WhiteboardState?, map: MindMapState? = nil) -> Bool {
        board == nil && map == nil
    }

    /// Whether Command-F is Find in Mind Map's: while a mind map has the
    /// keyboard. Everywhere else it is Find in PDF's.
    static func findsInTheMap(with map: MindMapState?) -> Bool {
        map != nil
    }

    /// The keys of the Mind Map menu's items, by title: given only while a
    /// map has the keyboard, so that none is taken from a page.
    static func mapKeys(with map: MindMapState?) -> [String: KeyboardShortcut] {
        guard map != nil else { return [:] }
        return [
            "Edit Title": KeyboardShortcut(.return), "Duplicate": KeyboardShortcut("d"),
            "Relationship": KeyboardShortcut("l"), "Fold": KeyboardShortcut("/"),
        ]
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

    /// The Mind Map menu, in the order the design lists it. Its items act
    /// on the map in the pane with the keyboard, and are greyed out when
    /// that pane shows none. Their keys are given only while a map has the
    /// keyboard, so that none is taken from a page.
    @ViewBuilder
    func mapItems(_ state: MindMapState?) -> some View {
        let can = { (command: MapCommand) in state?.can.contains(command.name) ?? false }
        let item = { (title: String, command: MapCommand) in
            Button(title) { workspace?.sendToMap(command) }
                .disabled(!can(command))
        }
        // Tab is the canvas's: Add Child has no key here.
        item("Add Child", .addChild)
        item("Add Sibling", .addSibling)
        item("Add Parent", .addParent)
        item("Edit Title", .editTitle)
            .keyboardShortcut(Self.mapKeys(with: state)["Edit Title"])
        item("Delete Topic Only", .deleteTopicOnly)
        item("Duplicate", .duplicate)
            .keyboardShortcut(Self.mapKeys(with: state)["Duplicate"])
        Divider()
        item("Relationship", .relationship)
            .keyboardShortcut(Self.mapKeys(with: state)["Relationship"])
        item("Boundary", .boundary)
        item("Summary", .summary)
        Divider()
        item("Checkbox", .checkbox)
        item("Marker…", .marker)
        item("Label…", .label)
        item("Link…", .link)
        item("Picture…", .picture)
        item("Note", .note)
        Divider()
        Menu("Colour") {
            ForEach(BoardColor.allCases, id: \.self) { color in
                Button(color.title) { workspace?.sendToMap(MapCommand.color(color)) }
            }
            Divider()
            Button("None") { workspace?.sendToMap(MapCommand.color(nil)) }
        }
        .disabled(!can(.color(nil)))
        Menu("Shape") {
            ForEach(MapStructure.menuOrder, id: \.self) { shape in
                Toggle(shape.title, isOn: Binding(get: { state?.shape == shape }, set: { _ in workspace?.sendToMap(MapCommand.shape(shape)) }))
            }
            Divider()
            Toggle("Same as the Map", isOn: Binding(get: { can(.shape(nil)) && state?.shape == nil }, set: { _ in workspace?.sendToMap(MapCommand.shape(nil)) }))
                .disabled(!can(.shape(nil)))
        }
        .disabled(!can(.shape(.map)))
        Menu("Look") {
            ForEach(MapLookName.allCases, id: \.self) { look in
                Toggle(look.title, isOn: Binding(get: { state?.look == look }, set: { _ in workspace?.sendToMap(MapCommand.look(look)) }))
            }
        }
        .disabled(!can(.look(.classic)))
        Divider()
        item("Fold", .fold)
            .keyboardShortcut(Self.mapKeys(with: state)["Fold"])
        item("Fold All", .foldAll)
        item("Unfold All", .unfoldAll)
        item("Show Branch Only", .showBranchOnly)
        item("Show Whole Map", .showWholeMap)
    }

    /// Whether a View menu zoom item can be chosen: with a whiteboard, or a
    /// mind map shown as a map, in the pane with the keyboard.
    func canZoom(_ command: MapCommand, _ map: MindMapState?) -> Bool {
        workspace?.whiteboardState != nil || map?.can.contains(command.name) == true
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
