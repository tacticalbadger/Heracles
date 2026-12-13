import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// The menu bar's way to a whiteboard: the window knows the board in the
/// pane with the keyboard, what can be done to it, and passes commands on.
@MainActor
struct WhiteboardCommandTests {
    let directory: URL
    let model: AppModel
    let workspace: Workspace
    let coordinator: WhiteboardCoordinator
    let window: NSWindow

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-board-command-tests-\(UUID().uuidString)")
        model = try AppModel(store: Store(dataDir: directory.appendingPathComponent("library").path))
        workspace = Workspace(model: model)
        coordinator = WhiteboardCoordinator(model: model)
        // What the menu bar can choose includes Paste, which asks the
        // board's clipboard what it holds: never the system's.
        coordinator.board.pasteboard = BoardHarness.clipboard()
        _ = NSApplication.shared
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = coordinator.board.scrollView
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
    }

    @Test func theseTestsNeverLookAtTheSystemsClipboard() {
        // What can be chosen from the menu bar includes Paste, which asks
        // the board's clipboard what it holds.
        #expect(coordinator.board.pasteboard !== NSPasteboard.general)
    }

    /// Make a whiteboard, open it in the focused pane, and show it as its pane would.
    private func openBoard() throws -> Note {
        let note = try #require(workspace.createNote(.whiteboard))
        coordinator.show(noteID: note.id, editable: true, change: nil)
        workspace.register(coordinator.board, in: workspace.tree.focusedLeafID)
        return note
    }

    @Test func theWindowKnowsTheStateOfTheBoardWithTheKeyboard() throws {
        #expect(workspace.whiteboardState == nil, "with nothing open")
        _ = try #require(workspace.createNote(.page))
        #expect(workspace.whiteboardState == nil, "a page is no board")

        _ = try openBoard()
        var state = try #require(workspace.whiteboardState)
        #expect(state.tool == .select)
        #expect(state.zoom == 1)
        #expect(state.can.contains("zoomIn") && state.can.contains("tool.pen"))
        #expect(!state.can.contains("delete") && !state.can.contains("selectAll") && !state.can.contains("duplicate"))

        coordinator.board.change { $0.add(boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100))) }
        coordinator.board.select(["s"])
        state = try #require(workspace.whiteboardState)
        #expect(state.can.isSuperset(of: ["delete", "duplicate", "selectAll", "bringToFront", "undo", "color.red", "color.none"]))
        #expect(!state.can.contains("group"))
        coordinator.board.tool = .pen
        #expect(workspace.whiteboardState?.tool == .pen)

        // Another note in the pane, and there is no board with the keyboard.
        _ = try #require(workspace.createNote(.page))
        #expect(workspace.whiteboardState == nil)
    }

    @Test func aBoardInAnotherPaneIsNotTheOneWithTheKeyboard() throws {
        let note = try openBoard()
        let boardLeaf = workspace.tree.focusedLeafID
        workspace.splitFocused(.right)
        let other = workspace.tree.focusedLeafID
        #expect(other != boardLeaf)
        _ = try #require(workspace.createNote(.page))
        #expect(workspace.whiteboardState == nil, "the pane with the keyboard shows a page")
        workspace.tree.focus(boardLeaf)
        #expect(workspace.tree.activeNoteID == note.id)
        #expect(workspace.whiteboardState != nil)
    }

    @Test func aCommandSentReachesTheBoardInTheFocusedPane() throws {
        _ = try openBoard()
        workspace.send(.tool(.pen))
        #expect(coordinator.board.tool == .pen)
        coordinator.board.change { $0.add(boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100))) }
        coordinator.board.select(["s"])
        workspace.send(.duplicate)
        #expect(coordinator.board.document.items.count == 2)
        workspace.send(.zoomIn)
        #expect(coordinator.board.zoom == 1.25)
        workspace.send(.color(.pink))
        #expect(coordinator.board.color == .pink)
    }

    @Test func aCommandSentWithNoBoardOpenDoesNothing() throws {
        _ = try openBoard()
        coordinator.board.change { $0.add(boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100))) }
        coordinator.board.select(["s"])
        _ = try #require(workspace.createNote(.page))
        workspace.send(.delete)
        workspace.send(.tool(.pen))
        #expect(coordinator.board.document.items.count == 1)
        #expect(coordinator.board.tool == .select)
    }

    @Test func commandDBelongsToTheBoardWhileOneHasTheKeyboard() throws {
        #expect(HeraclesCommands.duplicatesTheNote(with: nil), "everywhere else Command-D copies the note")
        _ = try openBoard()
        #expect(!HeraclesCommands.duplicatesTheNote(with: workspace.whiteboardState))
        // With nothing selected the board's Duplicate cannot be chosen, and the key does nothing.
        #expect(workspace.whiteboardState?.can.contains("duplicate") == false)
        let notes = model.library.notebooks[0].children.count
        workspace.send(.duplicate)
        #expect(model.library.notebooks[0].children.count == notes, "the whole board is not copied by a slip")
    }

    @Test func everyCommandHasANameOfItsOwn() {
        let names = BoardCommand.all.map(\.name)
        #expect(Set(names).count == names.count)
        #expect(names.contains("tool.shape.diamond") && names.contains("color.none") && names.contains("exportPNG"))
        #expect(names.contains("heads.both"))
        #expect(BoardCommand.all.count == 18 + 8 + 10 + 3, "eighteen commands, eight tools, nine colours and none, and three ways an arrow has heads")
    }

    @Test func theMenuNamesEveryToolAndColour() {
        #expect(HeraclesCommands.boardTools.map(\.title) == ["Select", "Card", "Sticky Note", "Rectangle", "Ellipse", "Diamond", "Arrow", "Pen"])
        #expect(HeraclesCommands.boardTools.map(\.tool) == [
            .select, .card, .sticky, .shape(.rectangle), .shape(.ellipse), .shape(.diamond), .arrow, .pen,
        ])
        #expect(BoardColor.allCases.map(\.title) == ["Grey", "Red", "Orange", "Yellow", "Green", "Teal", "Blue", "Purple", "Pink"])
    }

    @Test func aBoardThatHasGoneIsForgotten() throws {
        _ = try openBoard()
        let leaf = workspace.tree.focusedLeafID
        workspace.register(nil, in: leaf)
        #expect(workspace.whiteboardState == nil)
    }
}
