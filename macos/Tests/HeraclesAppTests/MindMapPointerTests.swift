import AppKit
import Foundation
import Testing

@testable import HeraclesApp

extension MapHarness {
    /// A click: down and up at one place.
    func click(_ point: CGPoint, _ modifiers: NSEvent.ModifierFlags = [], clicks: Int = 1) {
        map.pointerDown(at: point, modifiers: modifiers, clicks: clicks)
        map.pointerUp(at: point, modifiers: modifiers)
    }

    /// A double-click: the first click and then the second, as the mouse sends them.
    func doubleClick(_ point: CGPoint, _ modifiers: NSEvent.ModifierFlags = []) {
        click(point, modifiers, clicks: 1)
        click(point, modifiers, clicks: 2)
    }

    /// A drag: down at one place, through the places between, and up at another.
    func drag(from start: CGPoint, to end: CGPoint, _ modifiers: NSEvent.ModifierFlags = [], steps: Int = 4, letGo: Bool = true) {
        map.pointerDown(at: start, modifiers: modifiers, clicks: 1)
        for step in 1...steps {
            let part = CGFloat(step) / CGFloat(steps)
            map.pointerDragged(to: CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part), modifiers: modifiers)
        }
        if letGo { map.pointerUp(at: end, modifiers: modifiers) }
    }

    func middle(_ id: String) -> CGPoint {
        let frame = frame(id)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    /// The middle of one of a topic's parts, in the map's coordinates.
    func middle(of part: KeyPath<TopicBox, CGRect?>, in id: String) throws -> CGPoint {
        let box = try #require(map.box(of: id))
        let rect = try #require(box[keyPath: part])
        let frame = frame(id)
        return CGPoint(x: frame.minX + rect.midX, y: frame.minY + rect.midY)
    }

    /// A place between two siblings that are one above the other, by the
    /// leading edge of the lower: in the gap, and over no topic.
    func gap(below upper: CGRect, above lower: String) -> CGPoint {
        CGPoint(x: frame(lower).minX + 4, y: (upper.maxY + frame(lower).minY) / 2)
    }

    /// A topic's frame together with everything that shows under it.
    func extent(_ id: String) -> CGRect {
        ([id] + map.document.descendants(of: id)).reduce(CGRect.null) { $0.union(frame($1)) }
    }
}

/// `treeMap`, and a floating topic `f` well away from it.
let treeWithFloating = mindMapJSON([
    #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
    #""id": "a2", "parent": "a""#, #""id": "b", "parent": "c""#, #""id": "d", "parent": "c""#,
    #""id": "f", "x": 300, "y": 300"#,
])

@MainActor
struct MindMapPointerTests {
    /// A map at its true size, so that points on the screen and on the map are one.
    private func harness(_ json: String = treeMap) -> MapHarness {
        let harness = MapHarness(json)
        harness.map.perform(.actualSize)
        return harness
    }

    /// Far from every topic and every gap.
    private func faraway(_ harness: MapHarness) -> CGPoint {
        CGPoint(x: harness.frame("d").maxX + 500, y: harness.frame("d").maxY + 400)
    }

    // MARK: Selecting

    @Test func aClickSelectsAndShiftAddsAndTakesAway() {
        let harness = harness()
        let map = harness.map
        harness.click(harness.middle("a"))
        #expect(map.selection == ["a"])
        harness.click(harness.middle("b"), .shift)
        #expect(map.selection == ["a", "b"])
        harness.click(harness.middle("a"), .shift)
        #expect(map.selection == ["b"])
        harness.click(harness.middle("d"))
        #expect(map.selection == ["d"], "a click on another selects that one alone")
        map.select(["a", "b"])
        harness.click(harness.middle("a"))
        #expect(map.selection == ["a"], "a click on one of several, let go without moving, selects it alone")
        #expect(!map.canUndo, "selecting is not a step")
        #expect(harness.changes == 0)
    }

    @Test func aClickOnEmptyCanvasSelectsNothing() {
        let harness = harness()
        let map = harness.map
        map.select(["b"])
        map.perform(.editTitle)
        #expect(map.typing == "b")
        harness.click(faraway(harness))
        #expect(map.selection.isEmpty)
        #expect(map.typing == nil, "and the typing ends")
        #expect(harness.window.firstResponder !== map.textView)
    }

    @Test func aBoxSelectsTheTopicsItTouches() {
        let harness = harness()
        let map = harness.map
        let b = harness.frame("b"), d = harness.frame("d")
        let start = CGPoint(x: b.minX - 10, y: b.minY - 5)
        let end = CGPoint(x: d.maxX + 10, y: d.maxY + 10)
        harness.drag(from: start, to: end, letGo: false)
        #expect(map.selectionBox == CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y))
        #expect(map.selection == ["b", "d"])
        map.pointerUp(at: end, modifiers: [])
        #expect(map.selectionBox == nil)
        #expect(map.selection == ["b", "d"])
        // With Shift the box adds to what is selected.
        let a1 = harness.frame("a1")
        harness.drag(from: CGPoint(x: a1.maxX + 20, y: a1.minY - 4), to: CGPoint(x: a1.maxX - 2, y: a1.midY), .shift)
        #expect(map.selection == ["a1", "b", "d"])
        // Without, it takes the selection's place.
        harness.drag(from: CGPoint(x: a1.maxX + 20, y: a1.minY - 4), to: CGPoint(x: a1.maxX - 2, y: a1.midY))
        #expect(map.selection == ["a1"])
        #expect(!map.canUndo)
    }

    // MARK: A topic's parts

    @Test func aClickOnTheFoldDotFoldsAndUnfolds() throws {
        let harness = harness()
        let map = harness.map
        let dot = try #require(map.layout.toggles["a"])
        // An open topic's ring is drawn, and pressed, while the pointer shows it.
        map.pointerMoved(to: dot)
        harness.click(dot)
        #expect(map.document.topics["a"]?.folded == true)
        #expect(map.layout.frames["a1"] == nil)
        let folded = try #require(map.layout.toggles["a"])
        harness.click(folded)
        #expect(map.document.topics["a"]?.folded == false)
        #expect(map.layout.frames["a1"] != nil)
        map.undo()
        #expect(map.document.topics["a"]?.folded == true, "each is one step")
        map.undo()
        #expect(map.document.topics["a"]?.folded == false)
        #expect(!map.canUndo)
    }

    @Test func aClickOnACheckboxTicksIt() throws {
        let harness = harness(tripMap())
        let map = harness.map
        let box = try harness.middle(of: \.checkbox, in: "a2")
        harness.click(box)
        #expect(map.document.topics["a2"]?.check == .todo)
        harness.click(try harness.middle(of: \.checkbox, in: "a2"))
        #expect(map.document.topics["a2"]?.check == .done)
        map.undo()
        #expect(map.document.topics["a2"]?.check == .todo, "one step each")
        #expect(map.typing == nil)
    }

    @Test func aClickOnTheLinkSignOpensTheLink() throws {
        let harness = harness()
        let map = harness.map
        map.change { $0.update(["b"]) { $0.href = "https://example.com" } }
        harness.click(try harness.middle(of: \.linkSign, in: "b"))
        #expect(harness.opened.count == 1)
        #expect(harness.opened.first?.href == "https://example.com")
        #expect(harness.opened.first?.beside == false)
        harness.click(try harness.middle(of: \.linkSign, in: "b"), .command)
        #expect(harness.opened.last?.beside == true, "beside with Command")
        #expect(map.typing == nil)
    }

    @Test func thePlusAddsAChild() throws {
        let harness = harness()
        let map = harness.map
        harness.click(harness.middle("b"))
        let plus = try #require(map.plusPoint)
        harness.click(plus)
        #expect(harness.children("b").count == 1)
        let made = try #require(harness.children("b").first)
        #expect(map.typing == made, "ready to type")
        #expect(map.selection == [made])
    }

    // MARK: Double-clicks

    @Test func aDoubleClickTypesInATitle() throws {
        let harness = harness()
        let map = harness.map
        let frame = harness.frame("b")
        let box = try #require(map.box(of: "b"))
        // At the start of its title: the caret goes there.
        let start = CGPoint(x: frame.minX + box.text.minX + 1, y: frame.minY + box.text.midY)
        harness.doubleClick(start)
        #expect(map.typing == "b")
        #expect(harness.window.firstResponder === map.textView)
        #expect(map.textView.selectedRange() == NSRange(location: 0, length: 0))
        #expect(harness.children("c") == ["a", "b", "d"], "no topic is made")
    }

    @Test func aDoubleClickOnEmptyCanvasMakesAFloatingTopic() throws {
        let harness = harness()
        let map = harness.map
        let place = faraway(harness)
        harness.doubleClick(place)
        let made = try #require(map.typing)
        #expect(map.document.floating.contains(made))
        #expect(harness.frame(made).contains(place), "there")
        #expect(harness.window.firstResponder === map.textView)
        harness.type("Later")
        harness.press(#selector(NSResponder.cancelOperation(_:)))
        #expect(harness.title(made) == "Later")
        map.undo()
        #expect(map.document.topics[made] == nil, "the topic and its title are one step")
    }

    @Test func aDoubleClickOnANoteTopicOpensTheNote() {
        let harness = harness()
        let map = harness.map
        map.change { $0.update(["b"]) { $0.title = []; $0.href = "heracles://note/note-1" } }
        harness.doubleClick(harness.middle("b"))
        #expect(harness.opened.map(\.href) == ["heracles://note/note-1"])
        #expect(harness.opened.last?.beside == false)
        #expect(map.typing == nil)
        harness.doubleClick(harness.middle("b"), .command)
        #expect(harness.opened.last?.beside == true)
    }

    // MARK: Dragging

    @Test func draggingATopicOntoAnotherMakesItItsLastChild() {
        let harness = harness()
        let map = harness.map
        harness.drag(from: harness.middle("b"), to: harness.middle("a1"))
        #expect(harness.children("a1") == ["b"])
        #expect(harness.children("c") == ["a", "d"])
        #expect(map.selection == ["b"], "what was moved is selected")
        #expect(map.drop == nil)
        harness.drag(from: harness.middle("d"), to: harness.middle("a"))
        #expect(harness.children("a") == ["a1", "a2", "d"], "the last child")
    }

    @Test func draggingItToAGapPutsItThere() {
        let harness = harness()
        let map = harness.map
        let place = harness.gap(below: harness.extent("a"), above: "b")
        harness.drag(from: harness.middle("d"), to: place, letGo: false)
        guard case .gap = map.drop?.mark else {
            Issue.record("a gap, not \(String(describing: map.drop))")
            return
        }
        map.pointerUp(at: place, modifiers: [])
        #expect(harness.children("c") == ["a", "d", "b"])
    }

    @Test func draggingItFarAwayFloatsIt() throws {
        let harness = harness()
        let map = harness.map
        let place = faraway(harness)
        let size = harness.frame("d").size
        harness.drag(from: harness.middle("d"), to: place)
        #expect(map.document.floating.contains("d"))
        #expect(map.document.topics["d"]?.parent == nil)
        #expect(harness.children("c") == ["a", "b"])
        // Where its ghost was, which was centred on the pointer: a main
        // topic floating is drawn smaller, from the same corner.
        let frame = harness.frame("d")
        #expect(abs(frame.minX - (place.x - size.width / 2)) <= 1 && abs(frame.minY - (place.y - size.height / 2)) <= 1)
    }

    @Test func draggingAFloatingTopicOntoATopicAttachesIt() {
        let harness = harness(treeWithFloating)
        let map = harness.map
        harness.drag(from: harness.middle("f"), to: harness.middle("b"))
        #expect(harness.children("b") == ["f"])
        #expect(map.document.floating.isEmpty)
        #expect(map.document.topics["f"]?.position == nil)
    }

    @Test func optionDragCopiesTheBranch() throws {
        let harness = harness()
        let map = harness.map
        let before = map.document
        harness.drag(from: harness.middle("a"), to: harness.middle("d"), .option)
        #expect(harness.children("c") == ["a", "b", "d"], "the original stays")
        #expect(harness.children("a") == ["a1", "a2"])
        let copy = try #require(harness.children("d").first)
        #expect(harness.children("d").count == 1)
        #expect(!["a", "a1", "a2"].contains(copy))
        #expect(harness.title(copy) == "a")
        #expect(harness.children(copy).map(harness.title) == ["a1", "a2"])
        #expect(map.selection == [copy], "what was put down is selected")
        map.undo()
        #expect(map.document == before, "one step")
    }

    @Test func optionDragPutsTheCopyInTheGapCountedWithTheOriginal() throws {
        let harness = harness()
        let map = harness.map
        // Where it already is: the copy goes after it, not before.
        let d = harness.frame("d")
        harness.drag(from: harness.middle("d"), to: CGPoint(x: d.minX - 4, y: d.midY + 2), .option, letGo: false)
        guard case .gap = map.drop?.mark else {
            Issue.record("a gap, not \(String(describing: map.drop))")
            return
        }
        map.pointerUp(at: CGPoint(x: d.minX - 4, y: d.midY + 2), modifiers: .option)
        #expect(harness.children("c").count == 4)
        #expect(Array(harness.children("c").prefix(3)) == ["a", "b", "d"])
        // Between a and b, the copy of d goes between them.
        let place = harness.gap(below: harness.extent("a"), above: "b")
        harness.drag(from: harness.middle("d"), to: place, .option)
        #expect(harness.children("c").count == 5)
        #expect(Array(harness.children("c").prefix(1)) == ["a"])
        #expect(harness.children("c")[2] == "b")
    }

    @Test func spaceHeldWithADragPansAndSelectsNothing() {
        let harness = harness()
        let map = harness.map
        map.isSpaceDown = true
        let before = harness.visible.origin
        let start = harness.middle("b")
        // One step: a real drag sees the map move under the pointer at each.
        harness.drag(from: start, to: CGPoint(x: start.x - 50, y: start.y - 30), steps: 1)
        let after = harness.visible.origin
        #expect(abs(after.x - (before.x + 50)) < 1 && abs(after.y - (before.y + 30)) < 1, "the map moves with the pointer")
        #expect(map.selection.isEmpty)
        #expect(map.selectionBox == nil)
        #expect(map.document.children(of: "c") == ["a", "b", "d"])
        map.isSpaceDown = false
    }

    @Test func aDragOfLessThanFourPointsIsAClick() {
        let harness = harness()
        let map = harness.map
        let before = map.document
        let start = harness.middle("b")
        harness.drag(from: start, to: CGPoint(x: start.x + 3.5, y: start.y), letGo: false)
        #expect(map.drop == nil, "not a drag yet")
        map.pointerUp(at: CGPoint(x: start.x + 3.5, y: start.y), modifiers: [])
        #expect(map.document == before)
        #expect(map.selection == ["b"])
        #expect(!map.canUndo)
        // Four on the screen is less on the map when it is closer.
        map.perform(.zoomIn)
        harness.drag(from: start, to: CGPoint(x: start.x + 3.5, y: start.y), letGo: false)
        #expect(map.press == .drag(ids: ["b"], size: harness.frame("b").size), "3.5 on the map is more than 4 on the screen at 125%")
        #expect(map.drop == nil, "over itself it lands nowhere")
        map.pointerUp(at: CGPoint(x: start.x + 3.5, y: start.y), modifiers: [])
        #expect(map.document == before, "left where it was")
        #expect(!map.canUndo)
    }

    @Test func theMapShowsWhereABranchWillLandBeforeItIsLetGo() {
        let harness = harness()
        let map = harness.map
        let before = map.document
        let start = harness.middle("d")
        map.pointerDown(at: start, modifiers: [], clicks: 1)
        #expect(map.drop == nil)
        map.pointerDragged(to: harness.middle("b"), modifiers: [])
        #expect(map.drop?.mark == .onto("b"))
        #expect(map.drop?.place == .child(of: "b", at: nil, side: nil))
        #expect(map.document == before)
        map.pointerDragged(to: harness.gap(below: harness.extent("a"), above: "b"), modifiers: [])
        guard case .gap = map.drop?.mark else {
            Issue.record("a gap, not \(String(describing: map.drop))")
            return
        }
        #expect(map.drop?.place == .child(of: "c", at: 1, side: nil))
        #expect(map.document == before)
        let place = faraway(harness)
        map.pointerDragged(to: place, modifiers: [])
        guard case .float(let ghost) = map.drop?.mark else {
            Issue.record("floating, not \(String(describing: map.drop))")
            return
        }
        #expect(ghost.size == harness.frame("d").size)
        #expect(map.document == before)
        #expect(!map.canUndo)
        #expect(harness.changes == 0, "nothing is saved while it is dragged")
        map.pointerUp(at: place, modifiers: [])
        #expect(map.document.floating == ["d"])
    }

    @Test func aBranchDraggedOverItselfLandsNowhere() {
        let harness = harness()
        let map = harness.map
        let before = map.document
        harness.drag(from: harness.middle("a"), to: harness.middle("a1"), letGo: false)
        #expect(map.drop?.mark != .onto("a1"))
        #expect(map.drop?.mark != .onto("a"))
        map.pointerDragged(to: harness.middle("a2"), modifiers: [])
        #expect(map.drop?.mark != .onto("a2"))
        map.pointerUp(at: harness.middle("a2"), modifiers: [])
        #expect(map.document == before)
        #expect(!map.canUndo)
    }

    @Test func theCentreIsNotDragged() {
        let harness = harness()
        let map = harness.map
        let before = map.document
        harness.drag(from: harness.middle("c"), to: faraway(harness), letGo: false)
        #expect(map.drop == nil)
        #expect(map.selectionBox == nil, "and draws no box")
        map.pointerUp(at: faraway(harness), modifiers: [])
        #expect(map.document == before)
        #expect(map.selection == ["c"], "a press on it selects it")
    }

    @Test func aDragIsOneStepToUndo() {
        let harness = harness()
        let map = harness.map
        let before = map.document
        harness.drag(from: harness.middle("b"), to: harness.middle("d"), steps: 12)
        #expect(harness.children("d") == ["b"])
        #expect(harness.changes == 1)
        map.undo()
        #expect(map.document == before)
        #expect(!map.canUndo)
        map.redo()
        #expect(harness.children("d") == ["b"])
    }

    @Test func escapeDuringADragDoesNothing() {
        let harness = harness()
        let map = harness.map
        let before = map.document
        map.select(["a"])
        harness.drag(from: harness.middle("b"), to: harness.middle("d"), letGo: false)
        #expect(map.drop?.mark == .onto("d"))
        map.canvas.keyDown(with: harness.keyEvent(53, "\u{1B}", []))
        #expect(map.drop == nil)
        map.pointerDragged(to: harness.middle("a1"), modifiers: [])
        #expect(map.drop == nil, "the drag is over")
        map.pointerUp(at: harness.middle("a1"), modifiers: [])
        #expect(map.document == before)
        #expect(!map.canUndo)
        #expect(map.selection == ["b"], "and Escape went to the drag, not to the selection")
        // And by the responder chain's Cancel.
        harness.drag(from: harness.middle("b"), to: harness.middle("d"), letGo: false)
        map.canvas.cancelOperation(nil)
        map.pointerUp(at: harness.middle("d"), modifiers: [])
        #expect(map.document == before)
    }

    @Test func draggingOneOfSeveralSelectedMovesThemAll() {
        let harness = harness()
        let map = harness.map
        harness.click(harness.middle("b"))
        harness.click(harness.middle("d"), .shift)
        harness.drag(from: harness.middle("b"), to: harness.middle("a1"))
        #expect(harness.children("a1") == ["b", "d"])
        #expect(harness.children("c") == ["a"])
        #expect(map.selection == ["b", "d"])
        #expect(harness.changes == 1)
    }

    @Test func draggingATopicThatIsNotSelectedMovesItAlone() {
        let harness = harness()
        let map = harness.map
        harness.click(harness.middle("b"))
        harness.drag(from: harness.middle("d"), to: harness.middle("a1"))
        #expect(harness.children("a1") == ["d"])
        #expect(harness.children("c") == ["a", "b"])
        #expect(map.selection == ["d"])
    }

    @Test func aDragBegunWhileATitleHasTheCaretKeepsWhatWasTyped() {
        let harness = harness()
        let map = harness.map
        map.select(["b"])
        map.perform(.editTitle)
        harness.type("x")
        harness.drag(from: harness.middle("b"), to: harness.middle("d"))
        #expect(map.typing == nil)
        #expect(harness.children("d") == ["b"])
        #expect(harness.title("b") == "bx")
        map.undo()
        #expect(harness.children("c") == ["a", "b", "d"])
        #expect(harness.title("b") == "bx", "the move is a step of its own after the typing")
    }

    // MARK: Relationships

    @Test func aRelationshipIsDrawnFromOneTopicToAnother() throws {
        let harness = harness()
        let map = harness.map
        map.isDrawingRelationship = true
        harness.drag(from: harness.middle("a1"), to: harness.middle("d"), letGo: false)
        #expect(map.relationshipEnd == harness.middle("d"))
        #expect(map.drop == nil, "nothing is moved")
        #expect(map.document.relations.isEmpty)
        map.pointerUp(at: harness.middle("d"), modifiers: [])
        let relation = try #require(map.document.relations.first)
        #expect(relation.from == "a1" && relation.to == "d")
        #expect(map.selection == [relation.id])
        #expect(!map.isDrawingRelationship, "the pointer selects again")
        #expect(map.relationshipEnd == nil)
        map.undo()
        #expect(map.document.relations.isEmpty, "one step")
    }

    @Test func aLineLetGoOnNothingDrawsNothing() {
        let harness = harness()
        let map = harness.map
        let before = map.document
        map.isDrawingRelationship = true
        harness.drag(from: harness.middle("a1"), to: faraway(harness))
        #expect(map.document == before)
        #expect(!map.isDrawingRelationship)
        // Let go on the topic it began on.
        map.isDrawingRelationship = true
        harness.drag(from: harness.middle("a1"), to: harness.middle("a1"))
        #expect(map.document == before)
        // A press on nothing.
        map.isDrawingRelationship = true
        harness.click(faraway(harness))
        #expect(!map.isDrawingRelationship)
        // Escape, mid-line.
        map.isDrawingRelationship = true
        harness.drag(from: harness.middle("a1"), to: harness.middle("d"), letGo: false)
        map.canvas.keyDown(with: harness.keyEvent(53, "\u{1B}", []))
        #expect(!map.isDrawingRelationship && map.relationshipEnd == nil)
        map.pointerUp(at: harness.middle("d"), modifiers: [])
        #expect(map.document == before)
        #expect(!map.canUndo)
    }

    @Test func aClickOnARelationshipSelectsItAndDeleteRemovesItAlone() throws {
        let json = mindMapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
            #""id": "a2", "parent": "a""#, #""id": "b", "parent": "c""#, #""id": "d", "parent": "c""#,
        ], [#"{"type": "mindRelation", "attrs": {"id": "r", "from": "a1", "to": "d"}}"#])
        let harness = harness(json)
        let map = harness.map
        // On the way the layout chose, round what is between its ends.
        let curve = try #require(map.layout.curves["r"])
        let on = curve.point(at: 0.3)
        #expect(map.layout.topic(at: on) == nil)
        harness.click(on)
        #expect(map.selection == ["r"])
        map.perform(.delete)
        #expect(map.document.relations.isEmpty)
        #expect(Set(map.document.topics.keys) == ["c", "a", "a1", "a2", "b", "d"])
        // A press on it is no drag.
        map.undo()
        let before = map.document
        harness.drag(from: on, to: faraway(harness))
        #expect(map.document == before)
        #expect(map.selectionBox == nil)
    }

    @Test func aClickOnABoundarysEdgeSelectsItAndDeleteLeavesItsTopics() throws {
        let json = mindMapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
            #""id": "a2", "parent": "a""#, #""id": "b", "parent": "c""#, #""id": "d", "parent": "c""#,
        ], [#"{"type": "mindBoundary", "attrs": {"id": "bb", "topics": ["a"]}}"#])
        let harness = harness(json)
        let map = harness.map
        let rect = try #require(map.layout.boundaries["bb"])
        let edge = CGPoint(x: rect.midX, y: rect.maxY - 2)
        #expect(map.layout.topic(at: edge) == nil)
        harness.click(edge)
        #expect(map.selection == ["bb"])
        map.perform(.delete)
        #expect(map.document.boundaries.isEmpty)
        #expect(Set(map.document.topics.keys) == ["c", "a", "a1", "a2", "b", "d"])
        // Inside, away from its edge, is empty canvas.
        map.undo()
        let inside = CGPoint(x: (harness.frame("a").maxX + harness.frame("a1").minX) / 2, y: harness.frame("a").midY)
        #expect(map.layout.topic(at: inside) == nil)
        harness.click(inside)
        #expect(map.selection.isEmpty)
    }

    // MARK: The pointer moving

    @Test func thePointerOverATopicOrItsDotShowsTheDot() throws {
        let harness = harness()
        let map = harness.map
        map.pointerMoved(to: harness.middle("a"))
        #expect(map.hovered == "a")
        let dot = try #require(map.layout.toggles["a"])
        map.pointerMoved(to: dot)
        #expect(map.hovered == "a", "the dot is its topic's")
        map.pointerMoved(to: faraway(harness))
        #expect(map.hovered == nil)
    }

    // MARK: The real thing

    @Test func aRealMouseEventReachesTheCanvas() throws {
        let harness = harness()
        let map = harness.map
        let canvas = map.canvas
        func event(_ type: NSEvent.EventType, at place: CGPoint) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: canvas.convert(place, to: nil), modifierFlags: [], timestamp: 0,
                windowNumber: harness.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        canvas.mouseDown(with: try event(.leftMouseDown, at: harness.middle("b")))
        canvas.mouseUp(with: try event(.leftMouseUp, at: harness.middle("b")))
        #expect(map.selection == ["b"])
        #expect(harness.window.firstResponder === canvas, "and the canvas has the keyboard")
        // And a drag, by the same road.
        let from = harness.middle("b"), to = harness.middle("d")
        canvas.mouseDown(with: try event(.leftMouseDown, at: from))
        canvas.mouseDragged(with: try event(.leftMouseDragged, at: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)))
        canvas.mouseDragged(with: try event(.leftMouseDragged, at: to))
        canvas.mouseUp(with: try event(.leftMouseUp, at: to))
        #expect(harness.children("d") == ["b"])
    }

    // MARK: What a reading of the mouse found

    /// The map at a zoom, where a point on the screen is not a point on the map.
    private func harness(at zoom: CGFloat, _ json: String = treeMap) -> MapHarness {
        let harness = harness(json)
        harness.map.viewport.zoom(to: zoom, around: nil)
        return harness
    }

    nonisolated private static let zooms: [CGFloat] = [0.25, 0.5, 1, 2]

    @Test(arguments: zooms) func aClickNearATopicsEdgeIsThatTopicsWhateverDotIsNear(zoom: CGFloat) throws {
        let harness = harness(at: zoom)
        let map = harness.map
        #expect(map.zoom == zoom)
        let before = map.document
        let a = harness.frame("a"), a1 = harness.frame("a1")
        harness.click(CGPoint(x: a.maxX - 1, y: a.midY))
        #expect(map.selection == ["a"], "\(zoom)")
        harness.click(CGPoint(x: a1.minX + 1, y: a1.midY))
        #expect(map.selection == ["a1"], "\(zoom)")
        #expect(map.document == before, "nothing is folded at \(zoom)")
        #expect(!map.canUndo)
    }

    @Test(arguments: zooms) func onlyADotThatIsDrawnTakesAClick(zoom: CGFloat) throws {
        let harness = harness(at: zoom)
        let map = harness.map
        let before = map.document
        let ring = try #require(map.layout.toggles["a"])
        // Not hovered and not selected, its ring is not drawn.
        harness.click(ring)
        #expect(map.document == before, "\(zoom)")
        #expect(map.hovered == nil)
        // The pointer there shows it, and then a click folds.
        map.pointerMoved(to: ring)
        #expect(map.hovered == "a")
        harness.click(ring)
        #expect(map.document.topics["a"]?.folded == true, "\(zoom)")
        // A folded topic's count is always drawn.
        map.hovered = nil
        map.select([])
        harness.click(try #require(map.layout.toggles["a"]))
        #expect(map.document.topics["a"]?.folded == false, "\(zoom)")
    }

    @Test(arguments: zooms) func aPressOnTheSelectedTopicDragsItAndOnlyThePlusAddsAChild(zoom: CGFloat) throws {
        let harness = harness(at: zoom)
        let map = harness.map
        harness.click(harness.middle("a"))
        let a = harness.frame("a")
        let start = CGPoint(x: a.maxX - 2, y: a.midY)
        harness.drag(from: start, to: CGPoint(x: start.x, y: start.y + 200), letGo: false)
        #expect(map.press == .drag(ids: ["a"], size: a.size), "\(zoom)")
        #expect(harness.children("a") == ["a1", "a2"])
        map.cancelPointer()
        map.pointerUp(at: start, modifiers: [])
        harness.click(try #require(map.plusPoint))
        #expect(harness.children("a").count == 3, "\(zoom)")
    }

    @Test func aPressOnANoteSignSelectsItsTopic() throws {
        let harness = harness()
        let map = harness.map
        let note = [JSONValue(text: #"{"type":"paragraph","content":[{"type":"text","text":"Ring first"}]}"#)!]
        map.change { $0.update(["b"]) { $0.note = note } }
        map.select(["a"])
        harness.click(try harness.middle(of: \.noteSign, in: "b"))
        #expect(map.selection == ["b"], "the note opened is the one pressed")
    }

    @Test func aBranchLetGoOverItsOwnGrandchildLandsNowhere() {
        let json = mindMapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
            #""id": "a11", "parent": "a1""#, #""id": "a111", "parent": "a11""#, #""id": "b", "parent": "c""#,
        ])
        let harness = harness(json)
        let map = harness.map
        let before = map.document
        for target in ["a11", "a111"] {
            harness.drag(from: harness.middle("a"), to: harness.middle(target), letGo: false)
            #expect(map.drop == nil, "\(target)")
            map.pointerUp(at: harness.middle(target), modifiers: [])
            #expect(map.document == before)
        }
        #expect(!map.canUndo)
    }

    @Test func aPressClearsWhatALostMouseUpLeft() {
        let harness = harness()
        let map = harness.map
        harness.drag(from: CGPoint(x: harness.frame("b").minX - 10, y: harness.frame("b").minY - 5), to: harness.middle("d"), letGo: false)
        #expect(map.selectionBox != nil)
        map.isDrawingRelationship = true
        map.pointerDown(at: harness.middle("a1"), modifiers: [], clicks: 1)
        map.pointerDragged(to: harness.middle("b"), modifiers: [])
        #expect(map.selectionBox == nil)
        // The mouse-up never comes; the next press starts clean.
        map.isDrawingRelationship = false
        map.pointerDown(at: harness.middle("d"), modifiers: [], clicks: 1)
        #expect(map.relationshipEnd == nil && map.selectionBox == nil && map.drop == nil)
        map.pointerUp(at: harness.middle("d"), modifiers: [])
        #expect(map.document.relations.isEmpty)
    }

    /// Not a check: pictures of what a drag shows, for a person to look at,
    /// written only when `HERACLES_MAP_PICTURES` names a folder.
    @Test func picturesOfADragAreWrittenWhenAskedFor() throws {
        guard let folder = ProcessInfo.processInfo.environment["HERACLES_MAP_PICTURES"] else { return }
        let harness = harness()
        let map = harness.map
        func shoot(_ name: String) throws {
            let bounds = try #require(map.layout.bounds).insetBy(dx: -260, dy: -120).integral
            let rep = try #require(map.canvas.bitmapImageRepForCachingDisplay(in: bounds))
            map.canvas.cacheDisplay(in: bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("drag-\(name).png"))
        }
        let bounds = try #require(map.layout.bounds)
        harness.drag(from: harness.middle("d"), to: harness.middle("a1"), letGo: false)
        try shoot("onto")
        map.pointerDragged(to: harness.gap(below: harness.extent("a"), above: "b"), modifiers: [])
        try shoot("gap")
        map.pointerDragged(to: CGPoint(x: bounds.maxX + 120, y: bounds.maxY + 40), modifiers: [])
        try shoot("float")
        map.cancelPointer()
        map.pointerUp(at: .zero, modifiers: [])
        let b = harness.frame("b"), d = harness.frame("d")
        harness.drag(from: CGPoint(x: b.minX - 10, y: b.minY - 5), to: CGPoint(x: d.maxX + 10, y: d.maxY + 10), letGo: false)
        try shoot("box")
        map.pointerUp(at: .zero, modifiers: [])
        map.isDrawingRelationship = true
        harness.drag(from: harness.middle("a1"), to: CGPoint(x: harness.frame("d").midX + 6, y: harness.frame("d").midY), letGo: false)
        try shoot("relationship")
        map.cancelPointer()
    }

    @Test func nothingIsDraggedOnATrashedMap() throws {
        let harness = harness(tripMap())
        let map = harness.map
        map.isEditable = false
        let before = map.document
        harness.drag(from: harness.middle("b"), to: harness.middle("f"), letGo: false)
        #expect(map.drop == nil)
        map.pointerUp(at: harness.middle("f"), modifiers: [])
        #expect(map.selection == ["b"], "selecting works")
        #expect(map.plusPoint == nil)
        harness.click(try #require(map.layout.toggles["d"]))
        harness.click(try harness.middle(of: \.checkbox, in: "a2"))
        harness.doubleClick(harness.middle("a1"))
        #expect(map.typing == nil)
        harness.doubleClick(CGPoint(x: harness.frame("f").maxX + 400, y: harness.frame("f").maxY + 400))
        map.isDrawingRelationship = true
        harness.drag(from: harness.middle("a1"), to: harness.middle("f"))
        #expect(map.document == before)
        #expect(!map.canUndo)
        // A box still selects.
        let f = harness.frame("f")
        harness.drag(from: CGPoint(x: f.minX - 10, y: f.minY - 10), to: CGPoint(x: f.midX, y: f.midY))
        #expect(map.selection == ["f"])
    }
}
