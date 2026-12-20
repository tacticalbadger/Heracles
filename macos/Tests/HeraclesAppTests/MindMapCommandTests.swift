import AppKit
import Foundation
import HeraclesCore
import SwiftUI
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

    @Test func theMindMapMenusKeysAreGivenOnlyWhileAMapHasTheKeyboard() {
        #expect(HeraclesCommands.mapKeys(with: nil).isEmpty)
        let state = MindMapState(can: [], zoom: 1, isOutline: false, look: .classic, shape: .map)
        let keys = HeraclesCommands.mapKeys(with: state)
        #expect(keys["Relationship"]?.key == KeyEquivalent("l") && keys["Relationship"]?.modifiers == .command)
        #expect(keys["Fold"]?.key == KeyEquivalent("/") && keys["Fold"]?.modifiers == .command)
        #expect(keys["Duplicate"]?.key == KeyEquivalent("d") && keys["Edit Title"]?.key == .return)
        // Command-D and Command-F are the map's with a map, the note's and
        // Find in PDF's without.
        #expect(HeraclesCommands.duplicatesTheNote(with: nil, map: nil) && !HeraclesCommands.findsInTheMap(with: nil))
        #expect(!HeraclesCommands.duplicatesTheNote(with: nil, map: state) && HeraclesCommands.findsInTheMap(with: state))
    }

    /// Make a mind map holding `treeMap`, open it in the focused pane, and
    /// show it as its pane would.
    @discardableResult
    private func openMap(editable: Bool = true) throws -> Note {
        let noteMade = workspace.createNote(.mindMap)
        let note = try #require(noteMade)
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
        let newPage = workspace.createNote(.page)
        _ = try #require(newPage)
        #expect(workspace.mindMapState == nil, "a page is no map")
        let newWhiteboard = workspace.createNote(.whiteboard)
        _ = try #require(newWhiteboard)
        #expect(workspace.mindMapState == nil, "nor is a whiteboard")

        try openMap()
        // Nothing selected: the view, the look, and the map's shape.
        var can = try state().can
        #expect(can.isSuperset(of: ["zoomIn", "zoomOut", "actualSize", "zoomToFit", "selectAll", "foldAll", "look.bold", "shape.org",
                                    "find", "outline.on"]))
        #expect(can.isDisjoint(with: ["shape.same", "color.red", "color.none", "addChild", "delete", "editTitle", "undo"]))
        // With nothing selected, nothing a topic carries and no branch to
        // show alone; and the map is always there to write out.
        #expect(can.isDisjoint(with: [
            "duplicate", "boundary", "summary", "checkbox", "marker", "label", "link", "picture", "note",
            "showBranchOnly", "showWholeMap", "outline.off",
        ]))
        #expect(can.isSuperset(of: ["exportPDF", "exportPNG", "exportOPML"]))
        #expect(workspace.mindMapState?.shape == .right)
        let fresh = try state()
        #expect(fresh.look == .classic && fresh.zoom == 1 && !fresh.isOutline)

        // The centre.
        map.select(["c"])
        can = try state().can
        #expect(can.isSuperset(of: ["addChild", "addSibling", "editTitle", "color.red", "color.none", "shape.org"]))
        #expect(can.isDisjoint(with: ["addParent", "delete", "deleteTopicOnly", "shape.same", "fold"]))
        #expect(workspace.mindMapState?.shape == .right)

        // A leaf.
        map.select(["a1"])
        can = try state().can
        #expect(can.isSuperset(of: ["addChild", "addSibling", "addParent", "delete", "deleteTopicOnly", "shape.timeline", "shape.same", "color.pink"]))
        #expect(!can.contains("fold"))
        #expect(workspace.mindMapState.map { $0.shape == nil } == true, "a branch that takes the map's shape")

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
        #expect(workspace.mindMapState?.can.isSuperset(of: ["showBranchOnly", "outline.on"]) == true)
        map.perform(.outline(true))
        var shown = try state()
        #expect(shown.isOutline, "View, as Outline is ticked")
        #expect(shown.can.contains("outline.off") && !shown.can.contains("outline.on"))
        #expect(shown.can.isDisjoint(with: ["zoomIn", "zoomOut", "actualSize", "zoomToFit"]), "the outline does not zoom")
        map.perform(.showBranchOnly)
        shown = try state()
        #expect(shown.can.contains("showWholeMap") && !shown.can.contains("showBranchOnly"), "the root shown is not shown again")
        map.select(["a1"])
        #expect(workspace.mindMapState?.can.contains("showBranchOnly") == true)
        map.perform(.showWholeMap)
        map.perform(.outline(false))
        shown = try state()
        #expect(!shown.isOutline && shown.can.contains("zoomIn") && !shown.can.contains("showWholeMap"))
    }

    @Test func aMapInTheTrashOffersOnlyItsView() throws {
        try openMap(editable: false)
        map.select(["a"])
        let can = try state().can
        // It is copied from, found in, and looked at as an outline or a
        // branch at a time.
        // And it is written out, as a whiteboard in the trash is.
        #expect(can == ["zoomIn", "zoomOut", "actualSize", "zoomToFit", "selectAll", "copy", "find", "outline.on", "showBranchOnly",
                        "exportPDF", "exportPNG", "exportOPML"])
    }

    @Test func commandDIsTheMapsWhileAMapHasTheKeyboard() throws {
        #expect(HeraclesCommands.duplicatesTheNote(with: nil, map: nil), "everywhere else Command-D copies the note")
        try openMap()
        #expect(workspace.whiteboardState == nil)
        #expect(!HeraclesCommands.duplicatesTheNote(with: workspace.whiteboardState, map: workspace.mindMapState))
        // It duplicates the topic selected, and not the whole map.
        map.select(["a"])
        #expect(workspace.mindMapState?.can.contains("duplicate") == true)
        let notes = model.library.notebooks[0].children.count
        let topics = map.document.topics.count
        workspace.sendToMap(MapCommand.duplicate)
        #expect(model.library.notebooks[0].children.count == notes, "the whole map is not copied")
        #expect(map.document.topics.count > topics)
        // Back on a page, Command-D is the note's again.
        let newPage = workspace.createNote(.page)
        _ = try #require(newPage)
        #expect(HeraclesCommands.duplicatesTheNote(with: workspace.whiteboardState, map: workspace.mindMapState))
    }

    @Test func commandFIsTheMapsThen() throws {
        #expect(!HeraclesCommands.findsInTheMap(with: nil), "Find in PDF keeps it")
        try openMap()
        #expect(HeraclesCommands.findsInTheMap(with: workspace.mindMapState))
        let newPage = workspace.createNote(.page)
        _ = try #require(newPage)
        #expect(!HeraclesCommands.findsInTheMap(with: workspace.mindMapState))
    }

    @Test func theLookAndTheShapeAndTheColourAreSet() throws {
        try openMap()
        // The look, as one step.
        workspace.sendToMap(MapCommand.look(.bold))
        #expect(map.document.look == .bold)
        #expect(workspace.mindMapState?.look == .bold)
        map.undo()
        #expect(map.document.look == .classic)
        #expect(!map.canUndo, "one step")

        // The map's shape, with nothing selected, as one step.
        workspace.sendToMap(MapCommand.shape(.org))
        #expect(map.document.topics["c"]?.structure == .org)
        #expect(workspace.mindMapState?.shape == .org)
        map.undo()
        #expect(map.document.topics["c"]?.structure == .right)
        #expect(!map.canUndo)

        // A branch's shape.
        map.select(["a"])
        workspace.sendToMap(MapCommand.shape(.timeline))
        #expect(map.document.topics["a"]?.structure == .timeline)
        #expect(map.document.topics["c"]?.structure == .right)
        #expect(workspace.mindMapState?.shape == .timeline)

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
        #expect(workspace.mindMapState?.shape == .org)
        workspace.sendToMap(MapCommand.shape(nil))
        #expect(map.document.topics["a"]?.structure == nil)
        #expect(workspace.mindMapState.map { $0.shape == nil } == true)
        // The map always has a shape: Same as the Map is not offered for the centre.
        map.select(["c"])
        #expect(workspace.mindMapState?.can.contains("shape.same") == false)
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
        #expect(workspace.mindMapState?.zoom == 1.25)
    }

    @Test func aMapThatHasGoneIsForgotten() throws {
        try openMap()
        workspace.registerMap(nil, in: workspace.tree.focusedLeafID)
        #expect(workspace.mindMapState == nil)
    }

    // A map and a page made of each other, and a file brought in.

    @Test func aMapIsMadeOfThePageInThePaneAndOpened() throws {
        let pageMade = workspace.createNote(.page)
        let page = try #require(pageMade)
        model.rename(page.id, to: "Weekend")
        model.saveDocument(page.id, content: #"{"type":"doc","content":[{"type":"heading","attrs":{"level":1,"blockId":"h1"},"content":[{"type":"text","text":"Friday"}]},{"type":"paragraph","attrs":{"blockId":"p1"},"content":[{"type":"text","text":"Ferry"}]}]}"#, origin: "test")
        // The page is open in an editor, with words typed and not yet saved.
        let editor = EditorCoordinator(model: model)
        let editorWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        editorWindow.isReleasedWhenClosed = false
        editorWindow.contentView = editor.editor.scrollView
        defer { editorWindow.close() }
        editor.show(noteID: page.id, editable: true, change: model.documentChange(for: page.id))
        editor.editor.select(.caret("h1", 6))
        editor.editor.insertText(" evening")
        #expect(model.document(for: page.id)?.content.contains("Friday evening") == false, "not saved yet")

        #expect(workspace.canMakeMindMap(of: workspace.activeNote))
        let made = try #require(workspace.makeMindMapOfActivePage())
        #expect(made.kind == .mindMap && made.title == "Weekend")
        #expect(workspace.activeNote?.id == made.id, "it is opened in the pane")
        let content = try #require(model.document(for: made.id)).content
        let document = try #require(MindMapDocument(json: content, newID: MindMapDocument.randomID))
        let main = document.children(of: document.rootID)
        #expect(main.map(document.plainTitle(of:)) == ["Friday evening"], "what was typed in the page is in the map")
        #expect(main.map { document.topics[$0]?.color } == [.blue], "a main topic the core made is given a colour")
        #expect(document.plainTitle(of: document.rootID) == "Weekend")
        #expect(model.library.note(page.id)?.kind == .page, "the page is left as it was")

        // A page in the trash is not made into a map, and nothing is made.
        model.trash(page.id)
        workspace.tree.open(page.id)
        let trashed = try #require(model.library.note(page.id))
        #expect(!workspace.canMakeMindMap(of: trashed))
        #expect(workspace.makeMindMapOfActivePage() == nil)
    }

    @Test func aPageIsMadeOfTheMapWithWhatWasJustTyped() throws {
        let note = try openMap()
        // The same map in a second pane, with a title being typed there.
        let other = MindMapCoordinator(model: model)
        other.map.pasteboard = BoardHarness.clipboard()
        let otherWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        otherWindow.isReleasedWhenClosed = false
        otherWindow.contentView = other.map.scrollView
        defer { otherWindow.close() }
        other.show(noteID: note.id, editable: true, change: model.documentChange(for: note.id))
        other.map.select(["d"])
        other.map.perform(.editTitle)
        other.map.textView.selectAll(nil)
        other.map.textView.insertText("Dinner", replacementRange: other.map.textView.selectedRange())
        // And one in this pane.
        map.select(["b"])
        map.perform(.editTitle)
        map.textView.selectAll(nil)
        map.textView.insertText("Breakfast", replacementRange: map.textView.selectedRange())

        #expect(workspace.canMakePage(ofMindMap: workspace.activeNote))
        let made = try #require(workspace.makePageOfActiveMindMap())
        #expect(made.kind == .page)
        #expect(workspace.activeNote?.id == made.id, "it is opened in the pane")
        let text = try #require(model.document(for: made.id)).content
        #expect(text.contains("Breakfast") && text.contains("Dinner"), "what was just typed in either view: \(text)")
        #expect(map.typing == nil && other.map.typing == nil)
    }

    @Test func aDuplicateOfTheMapHasWhatWasJustTyped() throws {
        defer {
            window.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let note = try openMap()
        map.select(["b"])
        map.perform(.editTitle)
        map.textView.selectAll(nil)
        map.textView.insertText("Breakfast", replacementRange: map.textView.selectedRange())
        #expect(model.document(for: note.id)?.content.contains("Breakfast") == false, "not saved yet")
        // Note ▸ Duplicate, which copies the map as the library has it.
        workspace.duplicateActive()
        let copy = try #require(workspace.activeNote)
        #expect(copy.id != note.id && copy.kind == .mindMap, "the copy is opened in the pane")
        let content = try #require(model.document(for: copy.id)).content
        #expect(content.contains("Breakfast"), "the title being typed is in the copy")
        #expect(map.typing == nil, "the views of the map were settled first, as for an export")
    }

    @Test func theItemsAreOfferedOnlyWhereTheyApply() throws {
        #expect(!workspace.canMakeMindMap(of: nil) && !workspace.canMakePage(ofMindMap: nil))
        let pageMade = workspace.createNote(.page)
        let page = try #require(pageMade)
        #expect(workspace.canMakeMindMap(of: page) && !workspace.canMakePage(ofMindMap: page))
        #expect(workspace.makePageOfActiveMindMap() == nil, "a page is no map")
        let boardMade = workspace.createNote(.whiteboard)
        let board = try #require(boardMade)
        #expect(!workspace.canMakeMindMap(of: board) && !workspace.canMakePage(ofMindMap: board))
        let note = try openMap()
        let shown = try #require(model.library.note(note.id))
        #expect(workspace.canMakePage(ofMindMap: shown) && !workspace.canMakeMindMap(of: shown))
        #expect(workspace.makeMindMapOfActivePage() == nil, "a map is no page")
        #expect(workspace.mindMapState?.can.isSuperset(of: ["exportPDF", "exportPNG", "exportOPML"]) == true)
        model.trash(note.id)
        let trashed = try #require(model.library.note(note.id))
        #expect(!workspace.canMakePage(ofMindMap: trashed))
        #expect(MapExport.pdf.fileExtension == "pdf" && MapExport.png.contentType == .png && MapExport.opml.fileExtension == "opml")
    }

    @Test func anXMindFileDroppedOnTheSidebarIsImported() throws {
        #expect(Workspace.importExtensions.contains("xmind"))
        let folder = directory.appendingPathComponent("files")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let content = #"[{"title":"Sheet","rootTopic":{"title":"Garden","children":{"attached":[{"title":"Beds"},{"title":"Shed"},{"title":"Pond"}]}}}]"#
        let file = folder.appendingPathComponent("Allotment.xmind")
        try storedZip([("content.json", Data(content.utf8))]).write(to: file)

        let imported = workspace.importFiles([file])
        let note = try #require(imported.first)
        #expect(imported.count == 1 && note.kind == .mindMap && note.title == "Allotment")
        #expect(workspace.activeNote?.id == note.id, "it is opened")
        let stored = try #require(model.document(for: note.id)).content
        let document = try #require(MindMapDocument(json: stored, newID: MindMapDocument.randomID))
        let main = document.children(of: document.rootID)
        #expect(main.map(document.plainTitle(of:)) == ["Beds", "Shed", "Pond"])
        #expect(main.map { document.topics[$0]?.color } == [.blue, .green, .orange])
    }
}

/// A zip that stores its files as they are, without squeezing them, as an
/// XMind file may: each file's header and bytes, the list of them, and the
/// record that ends it.
func storedZip(_ files: [(name: String, data: Data)]) -> Data {
    var out = Data()
    var central = Data()
    func le16(_ value: Int, into data: inout Data) { withUnsafeBytes(of: UInt16(value).littleEndian) { data.append(contentsOf: $0) } }
    func le32(_ value: UInt32, into data: inout Data) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    for (name, data) in files {
        let offset = UInt32(out.count)
        let crc = crc32(data)
        let nameBytes = Data(name.utf8)
        le32(0x0403_4b50, into: &out)
        for value in [20, 0, 0, 0, 0] { le16(value, into: &out) }
        le32(crc, into: &out)
        le32(UInt32(data.count), into: &out)
        le32(UInt32(data.count), into: &out)
        le16(nameBytes.count, into: &out)
        le16(0, into: &out)
        out.append(nameBytes)
        out.append(data)

        le32(0x0201_4b50, into: &central)
        for value in [20, 20, 0, 0, 0, 0] { le16(value, into: &central) }
        le32(crc, into: &central)
        le32(UInt32(data.count), into: &central)
        le32(UInt32(data.count), into: &central)
        le16(nameBytes.count, into: &central)
        for value in [0, 0, 0, 0] { le16(value, into: &central) }
        le32(0, into: &central)
        le32(offset, into: &central)
        central.append(nameBytes)
    }
    let centralOffset = UInt32(out.count)
    out.append(central)
    le32(0x0605_4b50, into: &out)
    for value in [0, 0, files.count, files.count] { le16(value, into: &out) }
    le32(UInt32(central.count), into: &out)
    le32(centralOffset, into: &out)
    le16(0, into: &out)
    return out
}

/// The CRC-32 a zip checks each file by.
func crc32(_ data: Data) -> UInt32 {
    let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 { value = value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
        return value
    }
    var crc: UInt32 = 0xFFFF_FFFF
    for byte in data { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
    return crc ^ 0xFFFF_FFFF
}
