import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// The menu bar's way to a mind map: the window knows the map in the pane
/// with the keyboard, what can be done to it, and passes commands on; and
/// the commands this task makes work, the look, the shape and the colour.
@MainActor
struct MindMapCommandTests {
    let directory: URL
    let model: AppModel
    let workspace: Workspace
    let coordinator: MindMapCoordinator
    let window: NSWindow

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-map-command-tests-\(UUID().uuidString)")
        model = try AppModel(store: Store(dataDir: directory.appendingPathComponent("library").path))
        workspace = Workspace(model: model)
        coordinator = MindMapCoordinator(model: model)
        // What the menu bar can choose asks the map's clipboard: never the system's.
        coordinator.map.pasteboard = BoardHarness.clipboard()
        _ = NSApplication.shared
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = coordinator.map.scrollView
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        window.layoutIfNeeded()
    }

    private var map: MindMapController { coordinator.map }

    /// Make a mind map holding `treeMap`, open it in the focused pane, and
    /// show it as its pane would.
    @discardableResult
    private func openMap(editable: Bool = true) throws -> Note {
        let note = try #require(workspace.createNote(.mindMap))
        model.saveDocument(note.id, content: treeMap, origin: "test")
        coordinator.show(noteID: note.id, editable: editable, change: model.documentChange(for: note.id))
        workspace.registerMap(coordinator.map, in: workspace.tree.focusedLeafID)
        return note
    }

    private func state() throws -> MindMapState {
        try #require(workspace.mindMapState)
    }

    @Test func everyCommandHasANameOfItsOwn() {
        let names = MapCommand.all.map(\.name)
        #expect(Set(names).count == names.count)
        #expect(names.contains("color.none") && names.contains("shape.same") && names.contains("look.ink"))
        #expect(names.contains("outline.on") && names.contains("outline.off") && names.contains("exportOPML"))
        #expect(MapCommand.all.count == 40 + 10 + 8 + 5, "forty commands, nine colours and none, seven shapes and the map's, five looks")
        #expect(MapStructure.menuOrder.map(\.title) == [
            "Mind Map", "Tree to the Right", "Tree to the Left", "Org Chart", "List", "Timeline", "Fishbone",
        ])
        #expect(Set(MapStructure.menuOrder) == Set(MapStructure.allCases))
        #expect(MapLookName.allCases.map(\.title) == ["Classic", "Boxes", "Soft", "Bold", "Ink"])
    }

    @Test func theMenuKnowsWhatCanBeDone() throws {
        #expect(workspace.mindMapState == nil, "with nothing open")
        _ = try #require(workspace.createNote(.page))
        #expect(workspace.mindMapState == nil, "a page is no map")
        _ = try #require(workspace.createNote(.whiteboard))
        #expect(workspace.mindMapState == nil, "nor is a whiteboard")

        try openMap()
        // Nothing selected: the view, the look, and the map's shape.
        var can = try state().can
        #expect(can.isSuperset(of: ["zoomIn", "zoomOut", "actualSize", "zoomToFit", "selectAll", "foldAll", "look.bold", "shape.org",
                                    "find", "outline.on"]))
        #expect(can.isDisjoint(with: ["shape.same", "color.red", "color.none", "addChild", "delete", "editTitle", "undo"]))
        // Not built yet, and so never offered; and with nothing selected,
        // nothing a topic carries and no branch to show alone.
        #expect(can.isDisjoint(with: [
            "duplicate", "boundary", "summary", "checkbox", "marker", "label", "link", "picture", "note",
            "showBranchOnly", "showWholeMap", "outline.off", "exportPDF", "exportPNG", "exportOPML",
        ]))
        #expect(try state().shape == .right)
        let fresh = try state()
        #expect(fresh.look == .classic && fresh.zoom == 1 && !fresh.isOutline)

        // The centre.
        map.select(["c"])
        can = try state().can
        #expect(can.isSuperset(of: ["addChild", "addSibling", "editTitle", "color.red", "color.none", "shape.org"]))
        #expect(can.isDisjoint(with: ["addParent", "delete", "deleteTopicOnly", "shape.same", "fold"]))
        #expect(try state().shape == .right)

        // A leaf.
        map.select(["a1"])
        can = try state().can
        #expect(can.isSuperset(of: ["addChild", "addSibling", "addParent", "delete", "deleteTopicOnly", "shape.timeline", "shape.same", "color.pink"]))
        #expect(!can.contains("fold"))
        #expect(try state().shape == nil, "a branch that takes the map's shape")

        // Two siblings: a colour for both, no one shape.
        map.select(["a", "b"])
        can = try state().can
        #expect(can.isSuperset(of: ["color.red", "color.none", "delete", "fold", "look.soft"]))
        #expect(can.isDisjoint(with: ["shape.org", "shape.same", "addChild", "addSibling", "editTitle"]))

        // While typing: the look, the shape and the colour can still be
        // chosen; Delete is the title's.
        map.select(["b"])
        map.perform(.editTitle)
        #expect(map.typing == "b")
        can = try state().can
        #expect(can.isSuperset(of: ["look.ink", "shape.org", "shape.same", "color.red"]))
        #expect(!can.contains("delete"))
    }

    @Test func theMenusFollowTheOutlineAndABranch() throws {
        try openMap()
        map.select(["a"])
        #expect(try state().can.isSuperset(of: ["showBranchOnly", "outline.on"]))
        map.perform(.outline(true))
        var shown = try state()
        #expect(shown.isOutline, "View, as Outline is ticked")
        #expect(shown.can.contains("outline.off") && !shown.can.contains("outline.on"))
        #expect(shown.can.isDisjoint(with: ["zoomIn", "zoomOut", "actualSize", "zoomToFit"]), "the outline does not zoom")
        map.perform(.showBranchOnly)
        shown = try state()
        #expect(shown.can.contains("showWholeMap") && !shown.can.contains("showBranchOnly"), "the root shown is not shown again")
        map.select(["a1"])
        #expect(try state().can.contains("showBranchOnly"))
        map.perform(.showWholeMap)
        map.perform(.outline(false))
        shown = try state()
        #expect(!shown.isOutline && shown.can.contains("zoomIn") && !shown.can.contains("showWholeMap"))
    }

    @Test func aMapInTheTrashOffersOnlyItsView() throws {
        try openMap(editable: false)
        map.select(["a"])
        let can = try state().can
        // And it is copied from, found in, and looked at as an outline or
        // a branch at a time.
        #expect(can == ["zoomIn", "zoomOut", "actualSize", "zoomToFit", "selectAll", "copy", "find", "outline.on", "showBranchOnly"])
    }

    @Test func commandDIsTheMapsWhileAMapHasTheKeyboard() throws {
        #expect(HeraclesCommands.duplicatesTheNote(with: nil, map: nil), "everywhere else Command-D copies the note")
        try openMap()
        #expect(workspace.whiteboardState == nil)
        #expect(!HeraclesCommands.duplicatesTheNote(with: workspace.whiteboardState, map: workspace.mindMapState))
        // It duplicates the topic selected, and not the whole map.
        map.select(["a"])
        #expect(try state().can.contains("duplicate"))
        let notes = model.library.notebooks[0].children.count
        let topics = map.document.topics.count
        workspace.sendToMap(MapCommand.duplicate)
        #expect(model.library.notebooks[0].children.count == notes, "the whole map is not copied")
        #expect(map.document.topics.count > topics)
        // Back on a page, Command-D is the note's again.
        _ = try #require(workspace.createNote(.page))
        #expect(HeraclesCommands.duplicatesTheNote(with: workspace.whiteboardState, map: workspace.mindMapState))
    }

    @Test func commandFIsTheMapsThen() throws {
        #expect(!HeraclesCommands.findsInTheMap(with: nil), "Find in PDF keeps it")
        try openMap()
        #expect(HeraclesCommands.findsInTheMap(with: workspace.mindMapState))
        _ = try #require(workspace.createNote(.page))
        #expect(!HeraclesCommands.findsInTheMap(with: workspace.mindMapState))
    }

    @Test func theLookAndTheShapeAndTheColourAreSet() throws {
        try openMap()
        // The look, as one step.
        workspace.sendToMap(MapCommand.look(.bold))
        #expect(map.document.look == .bold)
        #expect(try state().look == .bold)
        map.undo()
        #expect(map.document.look == .classic)
        #expect(!map.canUndo, "one step")

        // The map's shape, with nothing selected, as one step.
        workspace.sendToMap(MapCommand.shape(.org))
        #expect(map.document.topics["c"]?.structure == .org)
        #expect(try state().shape == .org)
        map.undo()
        #expect(map.document.topics["c"]?.structure == .right)
        #expect(!map.canUndo)

        // A branch's shape.
        map.select(["a"])
        workspace.sendToMap(MapCommand.shape(.timeline))
        #expect(map.document.topics["a"]?.structure == .timeline)
        #expect(map.document.topics["c"]?.structure == .right)
        #expect(try state().shape == .timeline)

        // The colour of every topic selected, as one step.
        map.select(["a", "b"])
        workspace.sendToMap(MapCommand.color(.pink))
        #expect(map.document.topics["a"]?.color == .pink && map.document.topics["b"]?.color == .pink)
        map.undo()
        #expect(map.document.topics["a"]?.color == nil && map.document.topics["b"]?.color == nil)
        map.redo()
        workspace.sendToMap(MapCommand.color(nil))
        #expect(map.document.topics["a"]?.color == nil && map.document.topics["b"]?.color == nil, "taken away")
        // With nothing selected there is nothing to colour.
        map.select([])
        workspace.sendToMap(MapCommand.color(.red))
        #expect(map.document.topics.values.allSatisfy { $0.color == nil })

        // Chosen with the caret in a title, the typing goes on.
        map.select(["b"])
        map.perform(.editTitle)
        let text = try #require(window.firstResponder as? TopicTextView)
        text.insertText("x", replacementRange: text.selectedRange())
        workspace.sendToMap(MapCommand.look(.ink))
        workspace.sendToMap(MapCommand.color(.green))
        #expect(map.document.look == .ink && map.document.topics["b"]?.color == .green)
        #expect(map.typing == "b" && window.firstResponder === text)
        #expect(map.document.plainTitle(of: "b") == "bx")
    }

    @Test func aShapeOnABranchIsTakenAwayWithSameAsTheMap() throws {
        try openMap()
        map.select(["a"])
        workspace.sendToMap(MapCommand.shape(.org))
        #expect(map.document.topics["a"]?.structure == .org)
        #expect(try state().shape == .org)
        workspace.sendToMap(MapCommand.shape(nil))
        #expect(map.document.topics["a"]?.structure == nil)
        #expect(try state().shape == nil)
        // The map always has a shape: Same as the Map is not offered for the centre.
        map.select(["c"])
        #expect(try state().can.contains("shape.same") == false)
        workspace.sendToMap(MapCommand.shape(nil))
        #expect(map.document.topics["c"]?.structure == .right)
        map.select([])
        workspace.sendToMap(MapCommand.shape(nil))
        #expect(map.document.topics["c"]?.structure == .right)
    }

    @Test func zoomItemsActOnTheMapWithTheKeyboard() throws {
        try openMap()
        workspace.zoom(.zoomIn, .zoomIn)
        #expect(map.zoom == 1.25)
        #expect(try state().zoom == 1.25)
    }

    @Test func aMapThatHasGoneIsForgotten() throws {
        try openMap()
        workspace.registerMap(nil, in: workspace.tree.focusedLeafID)
        #expect(workspace.mindMapState == nil)
    }
}
