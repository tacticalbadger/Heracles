import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

// The harness answers the three conversions as the app does: with the
// core's own functions, which need no library.
extension MapHarness {
    func mindMap(_ map: MindMapController, topicsOfText text: String) -> String? {
        let topics = mindMapFromText(text: text)
        return topics.isEmpty ? nil : topics
    }

    func mindMap(_ map: MindMapController, topicsOfBlocks document: String) -> String? {
        let topics = mindMapFromDocument(title: "", content: document)
        return topics.isEmpty ? nil : topics
    }

    func mindMap(_ map: MindMapController, blocksOfTopics document: String) -> String? {
        let blocks = documentFromMindMap(content: document, headingLevels: 0)
        return blocks.isEmpty ? nil : blocks
    }
}

/// Text on a clipboard that is handed over only when it is asked for, and
/// counts how often it was.
final class PromisedText: NSObject, NSPasteboardItemDataProvider, @unchecked Sendable {
    private let text: String
    nonisolated(unsafe) private(set) var reads = 0

    init(_ text: String) {
        self.text = text
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        reads += 1
        item.setString(text, forType: type)
    }
}

@MainActor
struct MindMapOutsideTests {
    /// A map with a clipboard of the test's own, which it gives back with
    /// `release`.
    private func harness(_ json: String) -> MapHarness {
        let harness = MapHarness(json)
        harness.map.pasteboard = NSPasteboard.withUniqueName()
        return harness
    }

    private func release(_ harness: MapHarness) {
        harness.map.pasteboard.releaseGlobally()
    }

    /// The topics a document's centre holds, as an indented list of titles.
    private func shape(_ document: MindMapDocument, under id: String? = nil) -> String {
        let top = id ?? document.rootID
        let base = document.depth(of: top)
        return document.descendants(of: top).map { id in
            String(repeating: "  ", count: document.depth(of: id) - base - 1) + document.plainTitle(of: id)
        }.joined(separator: "\n")
    }

    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-map-drop-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func pictureFile(_ name: String, in folder: URL) throws -> URL {
        let file = folder.appendingPathComponent(name)
        try MapHarness.png(width: 4, height: 4).write(to: file)
        return file
    }

    /// A drag over the canvas at a point of the map, carrying a clipboard.
    private func drag(_ clipboard: NSPasteboard, at point: CGPoint, on map: MindMapController) -> DragStandIn {
        let drag = DragStandIn(clipboard)
        drag.draggingLocation = map.canvas.convert(point, to: nil)
        return drag
    }

    private func source(of id: String, in map: MindMapController) -> String? {
        map.document.topics[id]?.image?["attrs"]?["src"]?.stringValue
    }

    // MARK: Copy

    @Test func aCopyIsTheMapsOwnAndBlocksAndAnIndentedList() throws {
        let json = mindMapJSON([
            #""id": "c""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a", "check": "done""#,
            #""id": "a11", "parent": "a1", "check": "todo""#, #""id": "b", "parent": "c""#,
        ])
        let harness = harness(json)
        defer { release(harness) }
        let map = harness.map
        map.select(["a"])
        #expect(map.canPerform(.copy))
        map.perform(.copy)
        let board = map.pasteboard
        #expect(board.string(forType: .string) == "a\n\t[x] a1\n\t\t[ ] a11")
        let own = try #require(board.string(forType: MindMapController.pasteboardType))
        let fragment = try #require(MindMapDocument(json: own))
        #expect(shape(fragment) == "a\n  a1\n    a11")
        #expect(fragment.topics["a1"]?.check == .done, "the copy keeps the ids it was copied with, and what they carry")
        let blocks = try #require(board.string(forType: BlockEditorController.pasteboardType))
        var ids = BlockIDs.sequential()
        let page = try #require(EditorDocument(json: blocks, ids: &ids))
        #expect(page.blocks.first?.kind == .bullet && page.blocks.first?.text.string == "a")
        #expect(map.document.json == MindMapDocument(json: json)?.json, "a copy changes nothing")

        // A topic that only stands for a note is copied, as text and as
        // blocks, with the name the map shows for it; the map's own copy
        // is as it is.
        map.change { $0.update(["b"]) { $0.title = []; $0.href = "heracles://note/note-1" } }
        map.select(["b"])
        map.perform(.copy)
        #expect(board.string(forType: .string) == "Trip plan")
        #expect(board.string(forType: BlockEditorController.pasteboardType)?.contains("Trip plan") == true)
        let keptJSON = try #require(board.string(forType: MindMapController.pasteboardType))
        let kept = try #require(MindMapDocument(json: keptJSON))
        #expect(kept.topics["b"]?.title.isEmpty == true && kept.topics["b"]?.href == "heracles://note/note-1")

        // The centre alone is not copied; among others, the others are.
        map.select(["c"])
        #expect(!map.canPerform(.copy) && !map.canPerform(.cut) && !map.canPerform(.duplicate))
        map.select(["c", "b"])
        map.perform(.copy)
        let othersJSON = try #require(board.string(forType: MindMapController.pasteboardType))
        let others = try #require(MindMapDocument(json: othersJSON))
        #expect(others.childOrder[others.rootID] == ["b"])
    }

    @Test func aCopyTakesItsBoundaryAndRelationshipWhenBothEndsAreInIt() throws {
        let harness = harness(tripMap())
        defer { release(harness) }
        let map = harness.map
        map.select(["a", "b"])
        map.perform(.copy)
        // Under one topic, so that they stay siblings a boundary can go round.
        map.select(["d"])
        map.perform(.paste)
        #expect(map.document.boundaries.count == 2 && map.document.relations.count == 2)
        let boundary = try #require(map.document.boundaries.first { $0.id != "bb" })
        #expect(boundary.topics.count == 1 && boundary.topics.allSatisfy { harness.title($0) == "b" && $0 != "b" })
        let relation = try #require(map.document.relations.first { $0.id != "r" })
        #expect(harness.title(relation.from) == "a1" && relation.from != "a1")
        #expect(harness.title(relation.to) == "b" && relation.to != "b")
        // The summary of both came with them.
        #expect(map.document.topics.values.filter { $0.summary != nil }.count == 2)
        map.undo()

        // With one end left behind, the relationship stays behind.
        map.select(["a"])
        map.perform(.copy)
        map.select([])
        map.perform(.paste)
        #expect(map.document.relations.count == 1 && map.document.boundaries.count == 1)
    }

    // MARK: Paste

    @Test func aPasteGoesUnderTheSelectedTopicWithNewIds() throws {
        let harness = harness(tripMap())
        defer { release(harness) }
        let map = harness.map
        map.select(["a"])
        map.perform(.copy)
        map.select(["b"])
        #expect(map.canPerform(.paste))
        map.perform(.paste)
        let pasted = harness.children("b")
        #expect(pasted.count == 1)
        let copy = try #require(pasted.first)
        #expect(!["a", "a1", "a2"].contains(copy))
        // The summary of it alone comes with it.
        #expect(shape(map.document, under: "b") == "a\n  a1\n  a2\ns")
        #expect(harness.children(copy).allSatisfy { !["a1", "a2"].contains($0) })
        #expect(map.selection == [copy], "what is pasted is selected")
        map.undo()
        #expect(harness.children("b").isEmpty, "one step")

        // Under a folded topic it is unfolded, so that what was pasted is seen.
        map.select(["d"])
        map.perform(.paste)
        #expect(map.document.topics["d"]?.folded == false)
        #expect(harness.children("d").count == 2)
        let seen = try #require(harness.children("d").last)
        #expect(map.layout.frames[seen] != nil)
    }

    @Test func withNothingSelectedItFloatsInTheMiddleOfWhatIsInView() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        map.select(["b"])
        map.perform(.copy)
        map.select([])
        map.perform(.paste)
        let copy = try #require(map.selection.first)
        #expect(map.document.floating == [copy])
        let frame = harness.frame(copy)
        let visible = map.visibleMap
        #expect(abs(frame.midX - visible.midX) <= 1 && abs(frame.midY - visible.midY) <= 1)

        // With several selected, the same.
        map.select(["a", "d"])
        map.perform(.paste)
        #expect(map.document.floating.count == 2)
    }

    @Test func pastedTwiceTheSecondLandsFurtherOn() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        map.select(["b"])
        map.perform(.copy)
        map.select([])
        map.perform(.paste)
        let first = try #require(map.selection.first)
        map.select([])
        map.perform(.paste)
        let second = try #require(map.selection.first)
        map.select([])
        map.perform(.paste)
        let third = try #require(map.selection.first)
        #expect(harness.frame(second).origin.x == harness.frame(first).origin.x + 16)
        #expect(harness.frame(second).origin.y == harness.frame(first).origin.y + 16)
        #expect(harness.frame(third).origin.x == harness.frame(first).origin.x + 32)
        #expect(harness.frame(third).origin.y == harness.frame(first).origin.y + 32)

        // A new copy begins again in the middle.
        map.select(["b"])
        map.perform(.copy)
        map.select([])
        map.perform(.paste)
        let again = try #require(map.selection.first)
        #expect(harness.frame(again).origin == harness.frame(first).origin)
    }

    @Test func textFromElsewhereIsTopicsByItsIndent() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        let board = map.pasteboard
        board.clearContents()
        board.setString("Plan\n\tBook\n\t\tFerry\n- Pack\n  - Passports\n", forType: .string)
        map.select(["b"])
        #expect(map.canPerform(.paste))
        map.perform(.paste)
        #expect(shape(map.document, under: "b") == "Plan\n  Book\n    Ferry\nPack\n  Passports")
        #expect(map.selection.count == 2 && map.selection.allSatisfy { harness.children("b").contains($0) })
    }

    @Test func oneLineIsOneTopic() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        let board = map.pasteboard
        board.clearContents()
        board.setString("Book the ferry", forType: .string)
        map.select(["b"])
        map.perform(.paste)
        #expect(shape(map.document, under: "b") == "Book the ferry")
        #expect(map.selection == Set(harness.children("b")))
    }

    @Test func aPasteKeepsToTheDepthLimitAndTakesThousandsOfLines() throws {
        let chain = (0...MindMapDocument.depthLimit).map { at in
            at == 0 ? #""id": "t0""# : #""id": "t\#(at)", "parent": "t\#(at - 1)""#
        }
        let deep = harness(mindMapJSON(chain))
        defer { release(deep) }
        let map = deep.map
        let board = map.pasteboard
        board.clearContents()
        board.setString("One more", forType: .string)
        // At the limit's last place it is taken; past it, nothing changes.
        map.select(["t99"])
        map.perform(.paste)
        #expect(deep.children("t99").count == 2)
        let before = map.document
        map.select(["t100"])
        map.perform(.paste)
        #expect(map.document == before)

        let many = harness(treeMap)
        defer { release(many) }
        many.map.pasteboard.clearContents()
        many.map.pasteboard.setString((1...5_000).map { "Line \($0)" }.joined(separator: "\n"), forType: .string)
        many.map.select(["b"])
        many.map.perform(.paste)
        #expect(many.children("b").count == 5_000)
        many.map.undo()
        #expect(many.children("b").isEmpty, "one step")
    }

    @Test func blocksCopiedInAPageArriveAsMakeAMindMapWouldMakeThem() throws {
        let editor = EditorHarness(h(1, "h", "Trip"), p("p", "Bring passports"), bullet("b", "Ferry", [bullet("m", "Morning")]))
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        editor.editor.select(.blocks(["h", "p", "b"]))
        let copied = editor.editor.copySelection(to: map.pasteboard)
        #expect(copied)
        map.select(["d"])
        map.perform(.paste)
        // A paragraph is the note of the topic before it, as Make a Mind
        // Map makes it, where the text of it would have made a topic.
        #expect(shape(map.document, under: "d") == "Trip\n  Ferry\n    Morning")
        let trip = try #require(harness.children("d").first)
        #expect(!(map.document.topics[trip]?.note.isEmpty ?? true))
    }

    @Test func topicsCopiedOnAMapArePastedInAPageAsAList() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        map.select(["a"])
        map.perform(.copy)
        let editor = EditorHarness(p("z"))
        editor.caret("z", 0)
        let pasted = editor.editor.paste(from: map.pasteboard)
        #expect(pasted)
        let lines = editor.outline.components(separatedBy: "\n")
        #expect(lines.contains { $0.hasPrefix("bullet#") && $0.hasSuffix(" a") })
        #expect(lines.contains { $0.hasPrefix("  bullet#") && $0.hasSuffix(" a1") })
        #expect(lines.contains { $0.hasPrefix("  bullet#") && $0.hasSuffix(" a2") })
    }

    @Test func aPastedPictureIsATopicHoldingIt() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        let board = map.pasteboard
        board.clearContents()
        board.setData(MapHarness.png(width: 8, height: 6), forType: .png)
        map.select(["b"])
        #expect(map.canPerform(.paste))
        map.perform(.paste)
        let topics = harness.children("b")
        #expect(topics.count == 1)
        let topic = try #require(topics.first)
        #expect(source(of: topic, in: map) == "heracles-image://local/image1")
        #expect(harness.pictures.stored.count == 1)
        #expect(map.selection == [topic])

        // With nothing selected it floats.
        map.select([])
        map.perform(.paste)
        #expect(map.document.floating.count == 1)
    }

    @Test func duplicateMakesTheNextSibling() throws {
        let harness = harness(tripMap())
        defer { release(harness) }
        let map = harness.map
        map.select(["a1"])
        #expect(map.canPerform(.duplicate))
        map.perform(.duplicate)
        let children = harness.children("a")
        #expect(children.count == 3 && children[0] == "a1" && children[2] == "a2")
        #expect(harness.title(children[1]) == "a1" && map.selection == [children[1]])
        #expect(map.pasteboard.string(forType: MindMapController.pasteboardType) == nil, "the clipboard is left alone")
        map.undo()
        #expect(harness.children("a") == ["a1", "a2"])

        // A floating topic, a little down and right of itself.
        map.select(["f"])
        map.perform(.duplicate)
        let copy = try #require(map.selection.first)
        #expect(copy != "f" && map.document.floating.contains(copy))
        let from = try #require(map.document.topics["f"]?.position)
        #expect(map.document.topics[copy]?.position == CGPoint(x: from.x + 16, y: from.y + 16))
    }

    @Test func cutIsOneStep() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        map.select(["a"])
        #expect(map.canPerform(.cut))
        map.perform(.cut)
        #expect(map.document.topics["a"] == nil && map.document.topics["a1"] == nil)
        #expect(map.pasteboard.string(forType: .string) == "a\n\ta1\n\ta2")
        map.undo()
        #expect(harness.children("c") == ["a", "b", "d"] && harness.children("a") == ["a1", "a2"])
        #expect(!map.canUndo)
    }

    // MARK: Drops

    @Test func aNoteFromTheSidebarBecomesATopicThatStandsForIt() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        map.noteID = "this-map"
        let canvas = map.canvas
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        clipboard.clearContents()
        clipboard.setString("note-1", forType: .sidebarNote)

        // Hovering over a topic, the topic is outlined; leaving, nothing is.
        let over = drag(clipboard, at: harness.middle("b"), on: map)
        let offered = canvas.draggingEntered(over)
        #expect(offered == .copy)
        #expect(map.drop?.mark == .onto("b"))
        canvas.draggingExited(over)
        #expect(map.drop == nil)

        let offered2 = canvas.draggingUpdated(over)
        #expect(offered2 == .copy)
        let taken = canvas.performDragOperation(over)
        #expect(taken)
        #expect(map.drop == nil)
        let made = try #require(harness.children("b").first)
        #expect(map.document.topics[made]?.href == "heracles://note/note-1")
        #expect(map.document.topics[made]?.title.isEmpty == true)
        #expect(map.selection == [made])
        map.undo()
        #expect(harness.children("b").isEmpty, "one step")

        // Far from anything, it floats there.
        let far = CGPoint(x: harness.frame("c").minX - 300, y: harness.frame("c").maxY + 250)
        let away = drag(clipboard, at: far, on: map)
        let offered3 = canvas.draggingUpdated(away)
        #expect(offered3 == .copy)
        guard case .float = map.drop?.mark else {
            Issue.record("a ghost shows where it floats")
            return
        }
        canvas.draggingEnded(away)
        #expect(map.drop == nil)
        let taken2 = canvas.performDragOperation(away)
        #expect(taken2)
        let floating = try #require(map.document.floating.first)
        let frame = harness.frame(floating)
        #expect(abs(frame.midX - far.x) <= 1 && abs(frame.midY - far.y) <= 1)
    }

    @Test func aNoteIsNotDroppedOnItself() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        map.noteID = "this-map"
        let before = map.document
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        clipboard.clearContents()
        clipboard.setString("this-map", forType: .sidebarNote)
        let itself = drag(clipboard, at: harness.middle("b"), on: map)
        let offered = map.canvas.draggingEntered(itself)
        #expect(offered == [])
        #expect(map.drop == nil)
        let taken = map.canvas.performDragOperation(itself)
        #expect(!taken)
        #expect(map.document == before)
    }

    @Test func aPictureFileDroppedOnATopicIsItsPicture() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        let canvas = map.canvas
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        clipboard.clearContents()
        clipboard.writeObjects([try pictureFile("Bay.png", in: folder) as NSURL])
        let over = drag(clipboard, at: harness.middle("b"), on: map)
        let offered = canvas.draggingEntered(over)
        #expect(offered == .copy)
        #expect(map.drop?.mark == .onto("b"))
        let taken = canvas.performDragOperation(over)
        #expect(taken)
        #expect(source(of: "b", in: map) == "heracles-image://local/image1")
        #expect(harness.children("b").isEmpty, "no topic is made")
        map.undo()
        #expect(map.document.topics["b"]?.image == nil, "one step")

        // A file that is not a picture, and one too large to read, are not taken.
        let words = folder.appendingPathComponent("notes.txt")
        try "words".write(to: words, atomically: true, encoding: .utf8)
        clipboard.clearContents()
        clipboard.writeObjects([words as NSURL])
        let offered2 = canvas.draggingEntered(drag(clipboard, at: harness.middle("b"), on: map))
        #expect(offered2 == [])
        let taken2 = canvas.performDragOperation(drag(clipboard, at: harness.middle("b"), on: map))
        #expect(!taken2)
        let large = folder.appendingPathComponent("Large.png")
        #expect(FileManager.default.createFile(atPath: large.path, contents: nil))
        let handle = try FileHandle(forWritingTo: large)
        try handle.truncate(atOffset: UInt64(MindMapController.largestPictureFile + 1))
        try handle.close()
        clipboard.clearContents()
        clipboard.writeObjects([large as NSURL])
        let taken3 = canvas.performDragOperation(drag(clipboard, at: harness.middle("b"), on: map))
        #expect(!taken3)
        #expect(map.document.topics["b"]?.image == nil && harness.pictures.stored.count == 1)
    }

    @Test func droppedOnEmptyCanvasItIsATopic() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        let canvas = map.canvas
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        clipboard.clearContents()
        clipboard.writeObjects([try pictureFile("Bay.png", in: folder) as NSURL, try pictureFile("Cove.png", in: folder) as NSURL])
        let far = CGPoint(x: harness.frame("c").minX - 300, y: harness.frame("c").maxY + 250)
        let away = drag(clipboard, at: far, on: map)
        let offered = canvas.draggingEntered(away)
        #expect(offered == .copy)
        guard case .float = map.drop?.mark else {
            Issue.record("a ghost shows where it floats")
            return
        }
        let taken = canvas.performDragOperation(away)
        #expect(taken)
        #expect(map.document.floating.count == 2, "a topic for each picture")
        #expect(map.document.floating.compactMap { source(of: $0, in: map) }.count == 2)
        #expect(map.selection == Set(map.document.floating))
        map.undo()
        #expect(map.document.floating.isEmpty, "one step")

        // On a map that cannot be changed, nothing is taken.
        map.isEditable = false
        let offered2 = canvas.draggingEntered(away)
        #expect(offered2 == [])
        let taken2 = canvas.performDragOperation(away)
        #expect(!taken2)
        #expect(map.document.floating.isEmpty)
    }

    // MARK: Elsewhere

    @Test func aPasteWithTheCaretInATitleIsTextInTheTitle() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        map.select(["b"])
        harness.key(36, "\r", .command)
        let title = try #require(harness.typingIn)
        title.setSelectedRange(NSRange(location: title.string.count, length: 0))
        let board = map.pasteboard
        board.clearContents()
        board.setString(" ferry\nat nine\r\nsharp", forType: .string)
        let item = NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "")
        #expect(title.validateUserInterfaceItem(item))
        title.paste(nil)
        #expect(title.string == "b ferry at nine sharp")
        #expect(map.typing == "b")
        #expect(harness.title("b") == "b ferry at nine sharp")
        #expect(harness.children("b").isEmpty, "no topic is made")

        // What is copied in a title goes to the same clipboard.
        title.setSelectedRange(NSRange(location: 0, length: 1))
        title.copy(nil)
        #expect(board.string(forType: .string) == "b")
    }

    // MARK: Colours, names and limits

    @Test func whatComesToHangFromTheCentreGetsABranchColour() throws {
        let json = mindMapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c", "color": "blue""#,
            #""id": "b", "parent": "c", "color": "green""#, #""id": "b1", "parent": "b""#,
        ])
        let harness = harness(json)
        defer { release(harness) }
        let map = harness.map
        let board = map.pasteboard
        board.clearContents()
        board.setString("One\nTwo\nThree", forType: .string)
        map.select(["c"])
        map.perform(.paste)
        let pasted = harness.children("c").dropFirst(2)
        #expect(pasted.map(harness.title) == ["One", "Two", "Three"])
        #expect(pasted.map { map.document.topics[$0]?.color } == [.orange, .purple, .red])
        map.undo()

        // Under a topic that is not the centre, none.
        map.select(["a"])
        map.perform(.paste)
        #expect(harness.children("a").count == 3)
        #expect(harness.children("a").allSatisfy { map.document.topics[$0]?.color == nil })
        map.undo()

        // A deeper topic copied and pasted on the centre.
        map.select(["b1"])
        map.perform(.copy)
        map.select(["c"])
        map.perform(.paste)
        let copy = try #require(map.selection.first)
        #expect(map.document.topics[copy]?.parent == "c" && map.document.topics[copy]?.color != nil)
        map.undo()

        // A note dropped where it becomes a child of the centre.
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        clipboard.clearContents()
        clipboard.setString("note-1", forType: .sidebarNote)
        let taken = map.canvas.performDragOperation(drag(clipboard, at: harness.middle("c"), on: map))
        #expect(taken)
        let note = try #require(map.selection.first)
        #expect(map.document.topics[note]?.parent == "c" && map.document.topics[note]?.color != nil)
    }

    @Test func aNoteThatIsGoneIsCopiedAsTheMapShowsIt() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        map.change { $0.update(["b"]) { $0.title = []; $0.href = "heracles://note/gone" } }
        map.select(["b"])
        map.perform(.copy)
        #expect(map.pasteboard.string(forType: .string) == "Missing note")
        #expect(map.pasteboard.string(forType: BlockEditorController.pasteboardType)?.contains("Missing note") == true)
    }

    @Test func noMoreThan20000LinesOfTextAreRead() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        map.pasteboard.clearContents()
        map.pasteboard.setString((1...20_050).map { "L\($0)" }.joined(separator: "\n"), forType: .string)
        map.select(["b"])
        map.perform(.paste)
        let pasted = harness.children("b")
        #expect(!pasted.isEmpty && pasted.count <= 20_000)
        #expect(pasted.last.map(harness.title) == "L20000")
        map.undo()
        #expect(harness.children("b").isEmpty, "one step")
    }

    @Test func picturesThatCannotBeTakenPasteNothing() throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        let large = folder.appendingPathComponent("Large.png")
        #expect(FileManager.default.createFile(atPath: large.path, contents: nil))
        let handle = try FileHandle(forWritingTo: large)
        try handle.truncate(atOffset: UInt64(MindMapController.largestPictureFile + 1))
        try handle.close()
        // As the Finder copies a file: the file, and its name as text.
        map.pasteboard.clearContents()
        map.pasteboard.writeObjects([large as NSURL])
        map.pasteboard.setString("Large.png", forType: .string)
        let before = map.document
        map.select(["b"])
        map.perform(.paste)
        #expect(map.document == before, "not the file's name as a topic")
    }

    @Test func aPasteOfBlankTextDoesNothingAndAFailedPasteDoesNotMoveTheNextOn() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        defer { harness.window.close() }
        let map = harness.map
        // Whether text is blank is not asked of the clipboard until the
        // paste: a paste of it does nothing, and is no step.
        for empty in ["", "   \n\t \n"] {
            map.pasteboard.clearContents()
            map.pasteboard.setString(empty, forType: .string)
            let before = map.document
            let changes = harness.changes
            for selected in [Set(["b"]), []] {
                map.select(selected)
                map.perform(.paste)
                #expect(map.document == before && harness.changes == changes, "\(empty.debugDescription): nothing is pasted")
                #expect(!map.canUndo && map.selection == selected, "\(empty.debugDescription): and it is no step")
            }
        }

        // A floating paste that lands nothing leaves the next where the first would be.
        map.pasteboard.clearContents()
        map.pasteboard.setString("Somewhere", forType: .string)
        map.isEditable = false
        map.select([])
        map.paste(from: map.pasteboard)
        map.isEditable = true
        map.perform(.paste)
        let first = try #require(map.selection.first)
        let frame = harness.frame(first)
        #expect(abs(frame.midX - map.visibleMap.midX) <= 1 && abs(frame.midY - map.visibleMap.midY) <= 1)
    }

    @Test func aPasteAfterFoldingGoesUnderTheAncestorThatShows() throws {
        let harness = harness(nestedMap)
        defer { release(harness) }
        defer { harness.window.close() }
        let map = harness.map
        map.select(["b"])
        map.perform(.copy)
        // What is selected is folded out of sight, and then Paste is chosen.
        map.select(["a11"])
        map.change { $0.setFolded(["a"], true) }
        #expect(map.selection == ["a"])
        map.perform(.paste)
        let pasted = try #require(map.selection.first)
        #expect(map.document.topics[pasted]?.parent == "a", "under the topic that shows selected, not the one folded away")
        #expect(harness.title(pasted) == "b" && map.layout.frames[pasted] != nil, "and it shows")
        #expect(harness.children("a11").isEmpty)
    }

    @Test func whetherAPasteCanBeChosenIsAskedOfTheClipboardsKindsAndNotOfWhatItHolds() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        defer { harness.window.close() }
        let map = harness.map
        // Text that is handed over only when it is read, as another app's is.
        let promise = PromisedText("Ferry")
        let item = NSPasteboardItem()
        item.setDataProvider(promise, forTypes: [.string])
        map.pasteboard.clearContents()
        map.pasteboard.writeObjects([item])
        map.select(["b"])
        #expect(map.canPerform(.paste), "text of some kind is there")
        let menuItem = NSMenuItem(title: "Paste", action: #selector(MindMapCanvasView.paste(_:)), keyEquivalent: "")
        #expect(map.canvas.validateUserInterfaceItem(menuItem))
        #expect(promise.reads == 0, "and none of it was read to say so")
        // The paste reads it.
        map.perform(.paste)
        #expect(promise.reads > 0)
        #expect(harness.children("b").map(harness.title) == ["Ferry"])
        // A file is a kind too: whether it is a picture is the paste's to find out.
        map.pasteboard.clearContents()
        map.pasteboard.writeObjects([URL(fileURLWithPath: "/nowhere/at-all.png") as NSURL])
        #expect(map.canPerform(.paste))
        // And a clipboard with nothing a map takes offers nothing.
        map.pasteboard.clearContents()
        #expect(!map.canPerform(.paste))
        map.pasteboard.setData(Data([1, 2, 3]), forType: NSPasteboard.PasteboardType("com.example.unknown"))
        #expect(!map.canPerform(.paste))
    }

    @Test func nothingIsPastedOnATrashedMap() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        map.select(["a"])
        map.perform(.copy)
        map.isEditable = false
        let before = map.document
        map.select(["b"])
        #expect(!map.canPerform(.paste) && !map.canPerform(.cut) && !map.canPerform(.duplicate))
        let item = NSMenuItem(title: "Paste", action: #selector(MindMapCanvasView.paste(_:)), keyEquivalent: "")
        #expect(!map.canvas.validateUserInterfaceItem(item))
        map.perform(.paste)
        map.perform(.cut)
        map.perform(.duplicate)
        #expect(map.document == before)
        // It is still copied from.
        #expect(map.canPerform(.copy))
        map.pasteboard.clearContents()
        map.perform(.copy)
        #expect(map.pasteboard.string(forType: .string) == "b")
    }

    @Test func theRightClickMenusPasteFloatsAtTheClick() throws {
        let harness = harness(treeMap)
        defer { release(harness) }
        let map = harness.map
        map.select(["a"])
        map.perform(.copy)
        let empty = CGPoint(x: harness.frame("b").maxX + 300, y: harness.frame("b").maxY + 200)
        let menu = try #require(map.context(at: empty))
        let index = menu.indexOfItem(withTitle: "Paste")
        #expect(menu.item(at: index)?.isEnabled == true)
        menu.performActionForItem(at: index)
        let copy = try #require(map.document.floating.first)
        #expect(map.selection == [copy])
        let frame = harness.frame(copy)
        #expect(abs(frame.midX - empty.x) <= 1 && abs(frame.midY - empty.y) <= 1)
    }
}
