import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

extension MapHarness {
    /// The bar's find field, put in the window as the bar holds it in a pane.
    func showFindBar() {
        if map.findField.superview == nil { window.contentView?.addSubview(map.findField) }
    }

    /// The text view that is typed in while the find field has the keyboard.
    var findEditor: NSTextView? {
        guard let editor = window.firstResponder as? NSTextView, editor.delegate === map.findField else { return nil }
        return editor
    }

    /// Type into the find field, a character at a time.
    func typeInFind(_ string: String) {
        for character in string {
            guard let editor = findEditor else { return }
            editor.insertText(String(character), replacementRange: editor.selectedRange())
        }
    }

    /// A key, as the keyboard sends it to the find field.
    func keyInFind(_ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags = []) {
        findEditor?.keyDown(with: keyEvent(code, characters, modifiers))
    }

    /// Each topic's title, by its id.
    var topicTitles: [String: String] {
        map.document.topics.mapValues { MindMapDocument.plainText($0.title) }
    }
}

/// A centre with four main topics whose titles are their ids: one found by
/// its title, one by a label and one by its note, and one not at all.
@MainActor
private func fruitMap() -> MapHarness {
    let harness = MapHarness(mindMapJSON([
        #""id": "c", "structure": "right""#, #""id": "Crab apple", "parent": "c""#, #""id": "pear", "parent": "c""#,
        #""id": "plum", "parent": "c""#, #""id": "fig", "parent": "c""#,
    ]))
    harness.map.change { document in
        document.update(["pear"]) { $0.labels = ["APPLE"] }
        document.update(["plum"]) { $0.note = noteBlocks("Two jars of applesauce") }
    }
    return harness
}

@MainActor
struct MindMapViewsTests {
    // MARK: The outline

    @Test func theOutlineIsTheSameMapAsRows() throws {
        let harness = MapHarness(tripMap())
        let map = harness.map
        map.perform(.outline(true))
        #expect(map.isOutline && map.layout.isOutline)
        // Depth first, a summary after the last of what it sums up, the
        // folded branch shut, and the floating topic last under the rule.
        let summed = map.document.topics["s"]?.summary ?? []
        let last = summed.last ?? "?"
        let rows = map.layout.order
        #expect(Set(rows) == ["c", "a", "a1", "a2", "b", "s", "d", "f"] && rows.first == "c" && rows.last == "f")
        #expect(rows.firstIndex(of: "s") == rows.firstIndex(of: last).map { $0 + (last == "a" ? 3 : 1) })
        #expect(rows.firstIndex(of: "a1") == 2 && rows.firstIndex(of: "d") == 6)
        #expect(harness.frame("a").minX == 22 && harness.frame("a1").minX == 44 && harness.frame("c").minX == 0)
        let rule = try #require(map.layout.rule)
        #expect(harness.frame("d").maxY < rule && rule < harness.frame("f").minY)
        // Every row is measured at the outline's level: a main topic is no
        // taller than any other.
        #expect(harness.frame("a").height == harness.frame("a1").height)
        #expect(harness.frame("c").height == harness.frame("a1").height)
        // The first row 20 in from the top left, the width of the pane
        // less 40, and no room to scroll sideways.
        #expect(abs(harness.frame("c").minX - harness.visible.minX - 20) < 0.5)
        #expect(abs(harness.frame("c").minY - harness.visible.minY - 20) < 0.5)
        let width = map.scrollView.contentSize.width
        #expect(map.layout.outlineWidth == width - 40)
        #expect(map.canvas.frame.width <= map.scrollView.contentView.bounds.width + 0.5)
        // A summary's row says so.
        #expect(map.box(of: "s")?.summaryTag != nil && map.box(of: "b")?.summaryTag == nil)

        // The width follows the pane.
        harness.window.setContentSize(NSSize(width: 640, height: 700))
        harness.window.layoutIfNeeded()
        #expect(map.layout.outlineWidth == map.scrollView.contentSize.width - 40)
        #expect(map.layout.outlineWidth != width - 40)

        map.perform(.outline(false))
        #expect(!map.isOutline && !map.layout.isOutline)
        #expect(map.layout.order.contains("f") && map.layout.lines.count > 0)
        #expect(map.box(of: "s")?.summaryTag == nil)
    }

    @Test func theSelectionAndTheUndoStepsCarryAcross() {
        let harness = MapHarness(tripMap())
        let map = harness.map
        map.select(["b"])
        map.perform(.color(.pink))
        map.perform(.outline(true))
        #expect(map.selection == ["b"])
        #expect(harness.visible.contains(harness.frame("b")), "what is selected is in view")
        #expect(map.canUndo)
        map.perform(.undo)
        #expect(map.document.topics["b"]?.color == .green, "a step made in the map is undone in the outline")
        map.perform(.redo)
        map.select(["a2"])
        map.perform(.moveUp)
        #expect(harness.children("a") == ["a2", "a1"])
        map.perform(.outline(false))
        #expect(map.selection == ["a2"])
        #expect(harness.visible.contains(harness.frame("a2")))
        map.perform(.undo)
        #expect(harness.children("a") == ["a1", "a2"], "and one made in the outline in the map")
        #expect(map.document.topics["b"]?.color == .pink)
    }

    @Test func nothingIsStoredAboutTheView() {
        let harness = MapHarness(tripMap())
        let map = harness.map
        let before = map.json
        map.perform(.outline(true))
        map.select(["a"])
        map.perform(.showBranchOnly)
        map.perform(.find)
        map.find("a2")
        map.findNext()
        map.endFinding()
        map.perform(.outline(false))
        map.perform(.showWholeMap)
        #expect(map.json == before)
        #expect(harness.changes == 0, "the host is never told the map changed")
        #expect(!map.canUndo, "and none of it is a step")
    }

    @Test func inTheOutlineTabMovesARowInAndShiftTabMovesItOut() {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.perform(.outline(true))
        map.select(["b"])
        let used = harness.key(48, "\t")
        #expect(used)
        #expect(harness.children("a") == ["a1", "a2", "b"], "in under the row above")
        #expect(map.selection == ["b"] && map.typing == nil, "no new topic is made")
        let used2 = harness.key(48, "\t", .shift)
        #expect(used2)
        #expect(harness.children("c") == ["a", "b", "d"], "and out again, after its parent")
        map.select(["a"])
        let used3 = harness.key(48, "\t", .shift)
        #expect(used3)
        #expect(harness.children("c") == ["a", "b", "d"], "a main topic is not moved out")
        map.undo()
        #expect(harness.children("a") == ["a1", "a2", "b"])
        // Return is still the map's.
        map.select(["d"])
        harness.key(36, "\r")
        #expect(map.typing.flatMap { map.document.topics[$0]?.parent } == "c")
    }

    @Test func upAndDownGoFromRowToRow() {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.perform(.outline(true))
        harness.key(125, "")
        #expect(map.selection == ["c"], "down with nothing selected goes to the first row")
        map.select(["a2"])
        harness.key(125, "")
        #expect(map.selection == ["b"])
        harness.key(126, "")
        harness.key(126, "")
        #expect(map.selection == ["a1"])
        harness.key(126, "")
        harness.key(126, "")
        harness.key(126, "")
        #expect(map.selection == ["c"], "and stays at the top")
    }

    @Test func leftFoldsAndThenGoesToTheParent() {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.perform(.outline(true))
        map.select(["a"])
        harness.key(123, "")
        #expect(map.document.topics["a"]?.folded == true)
        #expect(map.layout.frames["a1"] == nil)
        harness.key(123, "")
        #expect(map.selection == ["c"], "with nothing left to fold, left goes to the parent")
        map.select(["a"])
        harness.key(124, "")
        #expect(map.document.topics["a"]?.folded == false, "right unfolds")
        map.select(["a2"])
        harness.key(123, "")
        #expect(map.selection == ["a"])
    }

    @Test func tabWhileTypingKeepsTheCaret() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        harness.key(36, "\r", .command)
        let text = try #require(harness.typingIn)
        harness.type("x")
        // The switch flipped while typing: the caret stays on its row.
        map.perform(.outline(true))
        #expect(map.isOutline && map.typing == "b" && harness.window.firstResponder === text)
        harness.press(#selector(NSResponder.insertTab(_:)))
        #expect(harness.children("a") == ["a1", "a2", "b"])
        #expect(map.typing == "b" && harness.window.firstResponder === text, "the caret stays")
        harness.type("y")
        harness.press(#selector(NSResponder.insertBacktab(_:)))
        #expect(harness.children("c") == ["a", "b", "d"])
        #expect(map.typing == "b" && harness.window.firstResponder === text)
        harness.type("z")
        harness.press(#selector(NSResponder.cancelOperation(_:)))
        #expect(harness.topicTitles["b"] == "bxyz")
        // The text view sits on the row as it now is.
        let rect = try #require(map.titleRect(of: "b"))
        #expect(abs(text.frame.minX - rect.minX) < 0.5 && abs(text.frame.minY - rect.minY) < 0.5)
    }

    @Test func aBoundaryAndARelationshipAreNotSelectedInTheOutline() throws {
        let harness = MapHarness(tripMap())
        defer { harness.window.close() }
        let map = harness.map
        map.select(["bb", "r"])
        #expect(map.selection == ["bb", "r"])
        map.perform(.outline(true))
        #expect(map.selection.isEmpty, "the outline draws neither, so neither is selected")
        let before = map.document
        let used = harness.key(51, "\u{7F}")
        #expect(!used && map.document == before, "and Delete does nothing")
        #expect(!map.canPerform(.delete) && !map.canUndo)
        // Nor can either be selected there.
        map.select(["bb", "r", "a"])
        #expect(map.selection == ["a"])
        map.perform(.outline(false))
        #expect(map.selection == ["a"])
        // On the map, a relationship is selected only while both its ends show.
        map.select(["r"])
        map.change { $0.setFolded(["a"], true) }
        #expect(map.layout.frames["a1"] == nil && map.selection.isEmpty)
    }

    @Test func theOutlineEndsTheTypingOfARelationshipsWordsAndABoundarysTitle() throws {
        for id in ["r", "bb"] {
            let harness = MapHarness(tripMap())
            defer { harness.window.close() }
            let map = harness.map
            map.select([id])
            harness.key(36, "\r", .command)
            #expect(map.typing == id && !map.textView.isHidden, "\(id)")
            harness.type(" soon")
            // The outline draws no relationship and no boundary: there is
            // nowhere for the caret to be.
            map.perform(.outline(true))
            #expect(map.typing == nil && map.textView.isHidden, "\(id): the typing ends, and no text is left over the outline")
            #expect(harness.window.firstResponder === map.canvas, "\(id)")
            #expect(map.selection.isEmpty, "\(id)")
            let title = id == "r" ? map.document.relations.first?.title : map.document.boundaries.first?.title
            #expect(title.map(MindMapDocument.plainText) == (id == "r" ? "then soon" : "Later soon"), "\(id): what was typed is kept")
            map.undo()
            let undone = id == "r" ? map.document.relations.first?.title : map.document.boundaries.first?.title
            #expect(undone.map(MindMapDocument.plainText) == (id == "r" ? "then" : "Later") && !map.canUndo, "\(id): as one step")
        }
    }

    @Test func aRefreshThatFoldsAwayTheTopicBeingTypedInEndsTheTyping() throws {
        let harness = MapHarness(nestedMap)
        defer { harness.window.close() }
        let map = harness.map
        map.select(["a11"])
        harness.key(36, "\r", .command)
        harness.type("x")
        // Another view's map: it has what was typed, and has folded `a`.
        var theirs = map.document
        theirs.setFolded(["a"], true)
        map.refresh(json: theirs.json)
        #expect(map.layout.frames["a11"] == nil)
        #expect(map.typing == nil && map.textView.isHidden, "the typing ends: its title no longer shows")
        #expect(harness.window.firstResponder === map.canvas)
        #expect(map.selection == ["a"], "and its nearest ancestor that shows is selected")
        #expect(harness.title("a11") == "a11x", "what was typed is kept")
        // A letter typed then is not typed into what cannot be seen.
        harness.key(7, "y")
        #expect(harness.title("a11") == "a11x" && harness.title("a") == "y")
    }

    @Test func theOutlineDoesNotZoom() {
        let harness = MapHarness(tripMap())
        let map = harness.map
        map.perform(.zoomOut)
        map.perform(.outline(true))
        #expect(map.zoom == 1)
        #expect(!map.canPerform(.zoomIn) && !map.canPerform(.zoomOut) && !map.canPerform(.zoomToFit))
        map.perform(.zoomIn)
        map.scrollZoom(by: 0.5, at: .zero)
        #expect(map.zoom == 1 && map.scrollView.magnification == 1)
        #expect(!map.scrollView.allowsMagnification, "a pinch does nothing")
        map.perform(.outline(false))
        #expect(map.scrollView.allowsMagnification && map.canPerform(.zoomIn))
    }

    @Test func nothingFloatsFromADragInTheOutline() {
        let harness = MapHarness(tripMap())
        let map = harness.map
        map.perform(.outline(true))
        let below = CGPoint(x: 500, y: harness.frame("f").maxY + 300)
        harness.drag(from: harness.middle("b"), to: below)
        #expect(map.document.floating == ["f"])
        #expect(map.document.topics["b"]?.parent != nil)
        harness.drag(from: harness.middle("b"), to: harness.middle("a1"))
        #expect(map.document.topics["b"]?.parent == "a1", "a row dropped on a row goes under it")
        // A double-click below the rows makes no floating topic.
        harness.doubleClick(below)
        #expect(map.document.floating == ["f"] && map.typing == nil)
    }

    // MARK: One branch alone

    @Test func aBranchAloneIsLaidOutAsIfItWereTheMap() {
        let harness = MapHarness(tripMap())
        let map = harness.map
        map.select(["a"])
        #expect(map.canPerform(.showBranchOnly) && !map.canPerform(.showWholeMap))
        map.perform(.showBranchOnly)
        #expect(map.branch == "a")
        #expect(Set(map.layout.frames.keys) == ["a", "a1", "a2"])
        let alone = MapLayout.make(map.document, root: "a") { map.box(of: $0)?.size ?? .zero }
        #expect(map.layout == alone)
        #expect(map.selection == ["a"] && map.canPerform(.showWholeMap) && !map.canPerform(.showBranchOnly))
        #expect(!map.wholeMapButton.isHidden && map.wholeMapButton.superview === map.floatingView)
        #expect(map.wholeMapButton.frame.origin == CGPoint(x: 12, y: 12))

        // Select All, the arrow keys and Return know nothing else.
        map.perform(.selectAll)
        #expect(map.selection == ["a", "a1", "a2"])
        harness.key(53, "\u{1B}")
        harness.key(126, "")
        #expect(map.selection == ["a"])
        #expect(!map.canPerform(.addSibling) && !map.canPerform(.addParent) && !map.canPerform(.moveDown))
        harness.key(36, "\r")
        #expect(harness.children("c") == ["a", "b", "d"], "no sibling is added to the root shown")
        // Nothing floats from it.
        harness.doubleClick(CGPoint(x: harness.frame("a").minX - 300, y: harness.frame("a").minY - 300))
        #expect(map.document.floating == ["f"])
        // It cannot be dragged, as the centre cannot.
        harness.drag(from: harness.middle("a"), to: harness.middle("a1"))
        #expect(map.document.topics["a"]?.parent == "c")

        // As an outline too.
        map.perform(.outline(true))
        #expect(map.layout.order == ["a", "a1", "a2"])
        #expect(harness.frame("a").minY - harness.visible.minY > map.wholeMapButton.frame.maxY, "the button covers no row")
        map.select(["a1"])
        harness.key(48, "\t", .shift)
        #expect(map.document.topics["a1"]?.parent == "a", "a row is not moved out of the branch")
    }

    @Test func theButtonGoesBack() throws {
        let harness = MapHarness(tripMap())
        let map = harness.map
        map.select(["a"])
        map.perform(.showBranchOnly)
        map.select(["a1"])
        map.change { $0.update(["a1"]) { $0.note = noteBlocks("Book it") } }
        map.perform(.note)
        #expect(map.noteSheet != nil)
        // What a click on it sends. `performClick` would run an event loop
        // of its own inside the test, to show the button pressed.
        let button = map.wholeMapButton
        #expect(button.sendAction(button.action, to: button.target))
        #expect(map.noteSheet == nil, "the note closes")
        #expect(map.branch == nil && map.wholeMapButton.isHidden)
        #expect(map.layout.frames["c"] != nil && map.layout.frames["f"] != nil)
        #expect(map.selection == ["a1"] && harness.visible.contains(harness.frame("a1")))
    }

    @Test func aBranchThatGoesShowsTheWholeMap() {
        let harness = MapHarness(tripMap())
        let map = harness.map
        // Removed in another window.
        map.select(["a"])
        map.perform(.showBranchOnly)
        var theirs = map.document
        theirs.remove(["a"])
        map.refresh(json: theirs.json)
        #expect(map.branch == nil && map.layout.frames["c"] != nil && map.wholeMapButton.isHidden)

        // Deleted here, while it is the root shown.
        map.select(["b"])
        map.perform(.showBranchOnly)
        map.perform(.delete)
        #expect(map.document.topics["b"] == nil && map.branch == nil && map.layout.frames["c"] != nil)

        // Undone away.
        map.select(["d"])
        map.perform(.addChild)
        let made = map.typing
        harness.type("New")
        map.perform(.showBranchOnly)
        #expect(map.branch == made)
        map.perform(.undo)
        #expect(map.branch == nil && map.layout.frames["c"] != nil)
    }

    // MARK: Find

    @Test func findMarksTopicsByTitleLabelAndNote() {
        let harness = fruitMap()
        let map = harness.map
        map.perform(.find)
        #expect(map.isFinding)
        map.find("apple")
        #expect(map.found == ["Crab apple", "pear", "plum"], "in the map's order")
        #expect(map.foundIndex == nil)
        map.find("")
        #expect(map.found.isEmpty && map.foundCount.isEmpty)
        map.find("quince")
        map.findNext()
        #expect(map.found.isEmpty && map.foundCount == "No matches" && map.foundIndex == nil)
        // The marks follow the map.
        map.find("apple")
        map.findNext()
        map.findNext()
        #expect(map.foundIndex == 1)
        map.change { $0.update(["fig"]) { $0.labels = ["apple"] } }
        #expect(map.found == ["Crab apple", "pear", "plum", "fig"] && map.foundIndex == 1)
        map.change { $0.remove(["Crab apple"]) }
        #expect(map.found == ["pear", "plum", "fig"] && map.foundIndex == 0, "kept on the same topic")
        // With a branch alone, only what is shown.
        map.select(["pear"])
        map.perform(.showBranchOnly)
        map.find("apple")
        #expect(map.found == ["pear"])
    }

    @Test func itDoesNotMindCaseOrAccents() {
        let harness = MapHarness(mindMapJSON([#""id": "c""#, #""id": "Café", "parent": "c""#, #""id": "Crème brûlée", "parent": "c""#]))
        let map = harness.map
        map.find("cafe")
        #expect(map.found == ["Café"])
        map.find("CAFÉ")
        #expect(map.found == ["Café"])
        map.find("BRULEE")
        #expect(map.found == ["Crème brûlée"])
    }

    @Test func returnGoesToEachInTurnAndRound() throws {
        let harness = fruitMap()
        let map = harness.map
        harness.showFindBar()
        map.perform(.find)
        #expect(harness.findEditor != nil, "the field has the keyboard")
        harness.typeInFind("apple")
        #expect(map.found == ["Crab apple", "pear", "plum"])
        var went: [String] = []
        for _ in 0..<4 {
            harness.keyInFind(36, "\r")
            went.append(contentsOf: map.selection)
        }
        #expect(went == ["Crab apple", "pear", "plum", "Crab apple"])
        harness.keyInFind(36, "\r", .shift)
        #expect(map.selection == ["plum"] && map.foundIndex == 2)
        #expect(harness.findEditor != nil, "the keyboard stays in the field")
    }

    @Test func aTopicFoundInAFoldedBranchIsUnfolded() {
        let harness = MapHarness(tripMap())
        let map = harness.map
        let stored = map.json
        map.find("d1")
        map.findNext()
        #expect(map.document.topics["d"]?.folded == false)
        #expect(map.selection == ["d1"] && map.layout.frames["d1"] != nil)
        #expect(harness.visible.contains(harness.frame("d1")))
        #expect(harness.changes == 0 && !map.canUndo, "not a step, and not saved by itself")
        #expect(map.json != stored, "but in the map, to be saved with the next change")
        // A later change's step begins from the map unfolded.
        map.select(["b"])
        map.perform(.color(.red))
        #expect(harness.changes == 1)
        map.undo()
        #expect(map.document.topics["b"]?.color == .green)
        #expect(map.document.topics["d"]?.folded == false, "undoing it does not fold it again")

        // In the trash the map is read and not changed: it is shown
        // unfolded, and nothing is ever said to have changed.
        let trashed = MapHarness(tripMap())
        trashed.map.isEditable = false
        trashed.map.find("d1")
        trashed.map.findNext()
        #expect(trashed.map.selection == ["d1"] && trashed.map.layout.frames["d1"] != nil)
        #expect(trashed.changes == 0 && !trashed.map.canUndo)
    }

    @Test func escapeGivesTheKeyboardBack() {
        let harness = fruitMap()
        let map = harness.map
        harness.showFindBar()
        map.perform(.find)
        harness.typeInFind("plum")
        harness.keyInFind(36, "\r")
        harness.keyInFind(53, "\u{1B}")
        #expect(!map.isFinding && map.found.isEmpty)
        #expect(harness.window.firstResponder === map.canvas)
        #expect(map.selection == ["plum"])
        // Found again from an empty field.
        map.perform(.find)
        #expect(map.findField.stringValue.isEmpty)
    }

    @Test func theMenusStillActOnTheMapWhileTheFindFieldHasTheKeyboard() throws {
        let harness = fruitMap()
        let map = harness.map
        harness.showFindBar()
        map.select(["fig"])
        map.perform(.find)
        #expect(harness.findEditor != nil, "the field has the keyboard")
        // What a menu item, or its Command key, sends: Duplicate.
        let topics = map.document.topics.count
        #expect(map.canPerform(.duplicate))
        map.perform(.duplicate)
        #expect(map.document.topics.count == topics + 1)
    }

    @Test func lettersReturnAndDeleteInTheFindFieldAreTheFields() throws {
        let harness = fruitMap()
        let map = harness.map
        harness.showFindBar()
        map.select(["fig"])
        map.perform(.find)
        let titles = harness.topicTitles
        let editor = try #require(harness.findEditor)
        func leavesTheMap(_ what: String) {
            #expect(harness.topicTitles == titles, "\(what) adds, renames and removes no topic")
            #expect(map.typing == nil && map.noteSheet == nil && map.menu == nil, "\(what) is not the map's")
            #expect(harness.findEditor === editor, "\(what) leaves the keyboard in the field")
        }
        harness.keyInFind(35, "p")
        harness.keyInFind(37, "l")
        #expect(map.findField.stringValue == "pl")
        leavesTheMap("letters")
        harness.keyInFind(44, "/")
        leavesTheMap("a slash")
        harness.keyInFind(51, "\u{7F}")
        #expect(map.findField.stringValue == "pl")
        leavesTheMap("Delete")
        harness.keyInFind(36, "\r")
        leavesTheMap("Return")
        harness.keyInFind(36, "\r", .shift)
        leavesTheMap("Shift-Return")
        harness.keyInFind(48, "\t")
        leavesTheMap("Tab")
        harness.keyInFind(48, "\t", .shift)
        leavesTheMap("Shift-Tab")
        for (code, arrow) in [(123, 0xF702), (124, 0xF703), (125, 0xF701), (126, 0xF700)] {
            harness.keyInFind(UInt16(code), String(UnicodeScalar(arrow)!))
        }
        leavesTheMap("the arrows")
        // Whatever the field leaves goes up from it, and neither the canvas
        // nor the title's text view is on that way: Command-Z is the field's own.
        var responder: NSResponder? = editor
        while let next = responder {
            #expect(next !== map.canvas && next !== map.textView)
            responder = next.nextResponder
        }
        #expect(editor.allowsUndo)
        harness.keyInFind(53, "\u{1B}")
        #expect(harness.topicTitles == titles)
    }

    // MARK: Where the reader was

    @Test func aMapShownAgainIsInTheViewItWasLeftIn() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-map-views-\(UUID().uuidString)")
        let store = try Store(dataDir: directory.appendingPathComponent("library").path)
        let model = try AppModel(store: store)
        let notebook = model.library.notebooks[0].note
        let noteMade = model.createNote(.mindMap, in: notebook.id)
        let note = try #require(noteMade)
        let otherMade = model.createNote(.mindMap, in: notebook.id, title: "Other")
        let other = try #require(otherMade)
        model.saveDocument(note.id, content: tripMap(), origin: "elsewhere")
        let coordinator = MindMapCoordinator(model: model)
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = coordinator.map.scrollView
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        window.layoutIfNeeded()
        var places: [String: MapPlaceKept] = [:]
        coordinator.placeFor = { places[$0] }
        coordinator.keepPlace = { places[$0] = $1 }
        let map = coordinator.map
        func show(_ shown: Note) {
            coordinator.show(noteID: shown.id, editable: true, change: model.documentChange(for: shown.id))
        }

        // A branch alone, as an outline, while finding.
        show(note)
        map.select(["a"])
        map.perform(.showBranchOnly)
        map.perform(.outline(true))
        map.find("a1")
        let origin = map.visibleMap.origin
        show(other)
        #expect(places[note.id]?.isOutline == true && places[note.id]?.branch == "a")
        #expect(!map.isOutline && map.branch == nil && !map.isFinding, "another map opens as a map")
        show(note)
        #expect(map.isOutline && map.branch == "a" && map.layout.order == ["a", "a1", "a2"])
        #expect(!map.isFinding, "finding is not kept")
        #expect(abs(map.visibleMap.minY - origin.y) < 1 && abs(map.visibleMap.minX - origin.x) < 1)

        // The map, zoomed and scrolled, with its branch gone meanwhile.
        map.perform(.outline(false))
        map.viewport.zoom(to: 2, around: nil)
        map.center(on: CGPoint(x: 40, y: 40))
        let place = BoardPlace(origin: map.visibleMap.origin, zoom: 2)
        show(other)
        let saved = try #require(model.document(for: note.id))
        var theirs = try #require(MindMapDocument(json: saved.content))
        theirs.remove(["a"])
        model.saveDocument(note.id, content: theirs.json, origin: "elsewhere")
        show(note)
        #expect(!map.isOutline && map.branch == nil, "a branch whose topic has gone is not shown")
        #expect(map.zoom == 2 && places[note.id]?.place == place)
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: Pictures to look at

    /// Pictures of the three ways of looking, for a person to look at: only
    /// when `MAP_VIEW_SHOTS` names a folder to write them to.
    @Test func picturesToLookAt() throws {
        guard let folder = ProcessInfo.processInfo.environment["MAP_VIEW_SHOTS"] else { return }
        let directory = URL(fileURLWithPath: folder)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let json = mindMapJSON([
            #""id": "Holiday", "structure": "map""#,
            #""id": "Book flights", "parent": "Holiday", "color": "blue", "check": "done""#,
            #""id": "Compare fares", "parent": "Book flights""#, #""id": "Seats", "parent": "Book flights", "check": "todo""#,
            #""id": "Pack", "parent": "Holiday", "color": "green", "markers": ["🔥"]"#,
            #""id": "Clothes", "parent": "Pack""#, #""id": "Chargers", "parent": "Pack", "markers": ["⭐"]"#,
            #""id": "Things to see", "parent": "Holiday", "color": "orange", "folded": true"#,
            #""id": "Museum", "parent": "Things to see""#, #""id": "Old town", "parent": "Things to see""#,
            #""id": "Ready to go", "parent": "Holiday", "summary": ["Book flights", "Pack"]"#,
            #""id": "Budget", "parent": "Holiday", "color": "purple", "href": "https://example.com""#,
            #""id": "Ideas", "x": 420, "y": 300"#, #""id": "Maybe a boat trip", "x": 420, "y": 360"#,
        ])
        func harness(dark: Bool) -> MapHarness {
            let harness = MapHarness(json)
            harness.window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            harness.map.change { document in
                document.update(["Pack"]) { $0.labels = ["this week", "shared"] }
                document.update(["Budget"]) { $0.note = noteBlocks("Keep it under a thousand") }
                document.update(["Clothes"]) { $0.labels = ["apple"] }
            }
            return harness
        }
        func write(_ harness: MapHarness, _ name: String) throws {
            let view = harness.map.scrollView
            harness.window.displayIfNeeded()
            let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            harness.window.appearance?.performAsCurrentDrawingAppearance { view.cacheDisplay(in: view.bounds, to: rep) }
            let data = try #require(rep.representation(using: .png, properties: [:]))
            try data.write(to: directory.appendingPathComponent("\(name).png"))
        }
        for dark in [false, true] {
            let shown = harness(dark: dark)
            shown.map.perform(.outline(true))
            try write(shown, dark ? "outline-dark" : "outline-light")
        }
        let selected = harness(dark: false)
        selected.map.perform(.outline(true))
        selected.map.select(["Pack"])
        try write(selected, "outline-selected")
        selected.key(36, "\r")
        selected.type("Passports")
        try write(selected, "outline-typing")
        let branch = harness(dark: false)
        branch.map.select(["Pack"])
        branch.map.perform(.showBranchOnly)
        try write(branch, "branch-alone")
        let finding = harness(dark: false)
        // "Compare fares" and "Chargers" by their titles, "Pack" by a label.
        finding.map.find("ar")
        finding.map.findNext()
        try write(finding, "found")
    }
}
