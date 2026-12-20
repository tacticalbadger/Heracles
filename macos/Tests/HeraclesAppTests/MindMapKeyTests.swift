import AppKit
import Foundation
import Testing

@testable import HeraclesApp

extension MapHarness {
    /// A key pressed with the canvas holding the keyboard. True when the map used it.
    @discardableResult
    func key(_ code: UInt16, _ characters: String = "", _ modifiers: NSEvent.ModifierFlags = []) -> Bool {
        map.keyDown(keyEvent(code, characters, modifiers))
    }

    func keyEvent(_ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    /// The text view with the keyboard, when the caret is in a title.
    var typingIn: TopicTextView? { window.firstResponder as? TopicTextView }

    /// Type, a character at a time, into the title with the caret.
    func type(_ string: String) {
        for character in string {
            guard let view = typingIn else { return }
            view.insertText(String(character), replacementRange: view.selectedRange())
        }
    }

    func press(_ selector: Selector) {
        typingIn?.doCommand(by: selector)
    }

    /// A Command key, as the keyboard sends it to the title being typed in.
    @discardableResult
    func command(_ key: String, _ code: UInt16, shift: Bool = false) -> Bool {
        typingIn?.performKeyEquivalent(with: keyEvent(code, key, shift ? [.command, .shift] : [.command])) ?? false
    }

    func commandZ(shift: Bool = false) {
        command("z", 6, shift: shift)
    }

    func title(_ id: String) -> String { map.document.plainTitle(of: id) }

    /// The end of a key's event, at which the text view's history closes
    /// what the key did as one step.
    func endEvent() {
        RunLoop.current.run(mode: .default, before: Date())
    }

    func children(_ id: String) -> [String] { map.document.children(of: id) }
}

/// A centre `c` with three children `a`, `b` and `d` in a tree to the
/// right, `a` with two of its own.
let treeMap = mindMapJSON([
    #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
    #""id": "a2", "parent": "a""#, #""id": "b", "parent": "c""#, #""id": "d", "parent": "c""#,
])

/// A map just made: a centre `c` with no title, and nothing else.
var newMap: String { MindMapDocument(newID: { "c" }).json }

/// A centre `c` with three children in a tree to the right: `a`, which
/// holds `a1`, which holds `a11`, and `a2`; `b`; and `d`. A floating topic
/// `f` holds `f1`.
let nestedMap = mindMapJSON([
    #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
    #""id": "a11", "parent": "a1""#, #""id": "a2", "parent": "a""#, #""id": "b", "parent": "c""#,
    #""id": "d", "parent": "c""#, #""id": "f", "x": 300, "y": 300"#, #""id": "f1", "parent": "f""#,
])

@MainActor
struct MindMapKeyTests {
    @Test func tabAddsAChildReadyToType() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        let used = harness.key(48, "\t")
        #expect(used)
        let made = try #require(harness.children("b").first)
        #expect(map.selection == [made])
        #expect(map.typing == made)
        #expect(harness.window.firstResponder === map.textView)
        #expect(!map.textView.isHidden)
        #expect(map.textView.string.isEmpty, "the placeholder is not typed over")
        #expect(map.visibleMap.intersects(harness.frame(made)), "a topic just made is brought into view")
    }

    @Test func returnAddsASiblingBelow() throws {
        let harness = MapHarness(treeMap)
        harness.map.select(["a1"])
        harness.key(36, "\r")
        let children = harness.children("a")
        #expect(children.count == 3)
        #expect(children.first == "a1" && children.last == "a2")
        #expect(harness.map.typing == children[1])
    }

    @Test func shiftReturnAddsOneAbove() throws {
        let harness = MapHarness(treeMap)
        harness.map.select(["a1"])
        harness.key(36, "\r", .shift)
        let children = harness.children("a")
        #expect(children.count == 3)
        #expect(Array(children.dropFirst()) == ["a1", "a2"])
        #expect(harness.map.typing == children[0])
    }

    @Test func returnOnTheCentreAddsAChild() throws {
        let harness = MapHarness(treeMap)
        harness.map.select(["c"])
        harness.key(76, "\u{3}")
        let children = harness.children("c")
        #expect(children.count == 4 && children.last == harness.map.typing)
    }

    @Test func returnOnAFloatingTopicAddsAFloatingSibling() throws {
        let harness = MapHarness(tripMap())
        harness.map.select(["f"])
        harness.key(36, "\r")
        let made = try #require(harness.map.typing)
        #expect(harness.map.document.topics[made]?.parent == nil)
        #expect(harness.map.document.floating == ["f", made])
    }

    @Test func deleteRemovesTheBranchAndNeverTheCentre() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        let used = harness.key(51)
        #expect(used)
        #expect(map.document.topics["b"] == nil)
        #expect(map.selection == ["a2"], "the topic before it in reading order")
        map.select(["a"])
        harness.key(117)
        #expect(map.document.topics["a"] == nil && map.document.topics["a1"] == nil && map.document.topics["a2"] == nil)
        #expect(map.selection == ["c"])
        let onCentre = harness.key(51)
        #expect(!onCentre)
        #expect(map.document.topics["c"] != nil && harness.children("c") == ["d"])
        // Two steps, each undone on its own.
        map.undo()
        #expect(harness.children("c") == ["a", "d"])
    }

    @Test func theArrowsGoToTheNearestTopic() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        // With nothing selected an arrow selects the centre.
        let used = harness.key(124)
        #expect(used)
        #expect(map.selection == ["c"])
        harness.key(124)
        #expect(map.selection == ["b"], "the middle child, straight to the right")
        harness.key(126)
        #expect(map.selection == ["a"])
        harness.key(124)
        let child = try #require(map.selection.first)
        #expect(["a1", "a2"].contains(child))
        harness.key(123)
        #expect(map.selection == ["a"])
        harness.key(125)
        harness.key(125)
        #expect(map.selection == ["d"])
    }

    @Test func optionUpAndDownMoveATopicAmongItsSiblings() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        harness.key(126, "", .option)
        #expect(harness.children("c") == ["b", "a", "d"])
        #expect(map.selection == ["b"])
        // Nothing beyond the end of its run.
        let atTheTop = harness.key(126, "", .option)
        #expect(!atTheTop)
        harness.key(125, "", .option)
        harness.key(125, "", .option)
        #expect(harness.children("c") == ["a", "d", "b"])
        map.undo()
        #expect(harness.children("c") == ["a", "b", "d"])
    }

    @Test func commandSlashFoldsAndUnfolds() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["a"])
        harness.key(44, "/", .command)
        #expect(map.document.topics["a"]?.folded == true)
        #expect(map.layout.frames["a1"] == nil)
        harness.key(44, "/", .command)
        #expect(map.document.topics["a"]?.folded == false)
        // The centre and a topic with nothing under it do not fold.
        map.select(["c"])
        let onCentre = harness.key(44, "/", .command)
        map.select(["b"])
        let onLeaf = harness.key(44, "/", .command)
        #expect(!onCentre && !onLeaf)
    }

    @Test func escapeSelectsNothing() throws {
        let harness = MapHarness(treeMap)
        harness.map.select(["a", "b"])
        let used = harness.key(53, "\u{1B}")
        #expect(used)
        #expect(harness.map.selection.isEmpty)
    }

    @Test func commandReturnPutsTheCaretInTheTitleKeepingIt() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        harness.key(36, "\r", .command)
        #expect(map.typing == "b")
        #expect(harness.window.firstResponder === map.textView)
        #expect(map.textView.string == "b")
        #expect(map.textView.selectedRange() == NSRange(location: 1, length: 0))
        #expect(harness.children("c") == ["a", "b", "d"], "no topic is made")
        // Over the title, which the canvas does not draw while it is there.
        let box = try #require(map.box(of: "b"))
        let frame = harness.frame("b")
        #expect(map.textView.superview === map.canvas)
        #expect(map.textView.frame.origin == CGPoint(x: frame.minX + box.text.minX, y: frame.minY + box.text.minY))
        let inside = map.canvas.convert(CGPoint(x: map.textView.frame.midX, y: map.textView.frame.midY), to: map.canvas.superview)
        #expect(map.canvas.hitTest(inside) === map.textView)
        let outside = map.canvas.convert(CGPoint(x: harness.frame("a").midX, y: harness.frame("a").midY), to: map.canvas.superview)
        #expect(map.canvas.hitTest(outside) === map.canvas)
    }

    @Test func aLetterTypesANewTitleInPlaceOfTheOld() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        let used = harness.key(7, "x")
        #expect(used)
        #expect(map.typing == "b")
        #expect(harness.window.firstResponder === map.textView)
        #expect(harness.title("b") == "x")
        harness.type("yz")
        #expect(harness.title("b") == "xyz")
        harness.press(#selector(NSResponder.cancelOperation(_:)))
        map.undo()
        #expect(harness.title("b") == "b", "the new title is one step")
    }

    @Test func aLetterWithNothingSelectedDoesNothing() throws {
        let harness = MapHarness(treeMap)
        let before = harness.map.document
        let used = harness.key(7, "x")
        #expect(!used)
        #expect(harness.map.typing == nil && harness.map.document == before)
    }

    @Test func aLetterWithTwoSelectedDoesNothing() throws {
        let harness = MapHarness(treeMap)
        harness.map.select(["a", "b"])
        let used = harness.key(7, "x")
        #expect(!used)
        #expect(harness.map.typing == nil && harness.title("a") == "a" && harness.title("b") == "b")
    }

    @Test func aLetterWithCommandIsNotTyping() throws {
        let harness = MapHarness(treeMap)
        harness.map.select(["b"])
        let withCommand = harness.key(7, "x", .command)
        let withControl = harness.key(7, "x", .control)
        // Nor a function key's character.
        let functionKey = harness.key(122, "\u{F704}")
        #expect(!withCommand && !withControl && !functionKey)
        #expect(harness.map.typing == nil && harness.title("b") == "b")
    }

    @Test func spaceHeldIsForPanningAndTypesNothing() throws {
        let harness = MapHarness(treeMap)
        harness.map.select(["b"])
        let used = harness.key(49, " ")
        #expect(used)
        #expect(harness.map.isSpaceDown && harness.map.typing == nil)
        let up = NSEvent.keyEvent(
            with: .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: harness.window.windowNumber, context: nil,
            characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
        harness.map.canvas.keyUp(with: up)
        #expect(!harness.map.isSpaceDown)
    }

    @Test func aSlashWithNoCaretBeginsNoTitle() throws {
        let harness = MapHarness(treeMap)
        // With nothing selected it does nothing.
        let usedWithNothing = harness.key(44, "/")
        #expect(!usedWithNothing)
        // With a topic selected it opens the menu (MindMapMenuTests), and types nothing.
        harness.map.select(["b"])
        let used = harness.key(44, "/")
        #expect(used && harness.map.menuItems != nil)
        #expect(harness.map.typing == nil && harness.title("b") == "b")
    }

    @Test func optionSpaceIsNotTyping() throws {
        let harness = MapHarness(treeMap)
        harness.map.select(["b"])
        let used = harness.key(49, "\u{A0}", .option)
        #expect(!used)
        #expect(harness.map.typing == nil && harness.title("b") == "b" && !harness.map.isSpaceDown)
    }

    @Test func commandASelectsEveryTopicThatShows() throws {
        let harness = MapHarness(tripMap())
        // By the character, wherever the keyboard has it.
        let used = harness.key(12, "a", .command)
        #expect(used)
        #expect(harness.map.selection == Set(harness.map.layout.order))
        harness.map.select([])
        harness.map.perform(.selectAll)
        #expect(harness.map.selection == Set(harness.map.layout.order))
        #expect(!harness.map.selection.contains("d1"), "folded away")
    }

    // MARK: What is selected is what is shown

    @Test func foldingAnAncestorOfWhatIsSelectedSelectsTheAncestor() throws {
        let harness = MapHarness(nestedMap)
        defer { harness.window.close() }
        let map = harness.map
        map.select(["a1"])
        // The pointer is over `a`, whose fold dot shows, and the dot is clicked.
        map.hovered = "a"
        let dot = try #require(map.layout.toggles["a"])
        harness.click(dot)
        #expect(map.document.topics["a"]?.folded == true && map.layout.frames["a1"] == nil, "a1 is out of sight")
        #expect(map.selection == ["a"], "and its nearest ancestor that shows is selected in its place")
        // Delete acts on what the map shows selected and on nothing it does
        // not: the folded topic, whose dot counts what it holds, as one step.
        let used = harness.key(51, "\u{7F}")
        #expect(used)
        #expect(map.document.topics["a"] == nil && map.document.topics["b"] != nil)
        map.undo()
        #expect(map.document.topics["a"] != nil && map.document.topics["a1"] != nil && map.document.topics["a11"] != nil, "one step")
        #expect(map.selection == ["c"], "what the undo brought back is not selected by it")
        map.undo()
        #expect(map.document.topics["a"]?.folded == false && !map.canUndo)
    }

    @Test func tabAfterFoldAllMakesATopicThatShows() throws {
        let harness = MapHarness(nestedMap)
        defer { harness.window.close() }
        let map = harness.map
        map.select(["a1"])
        map.perform(.foldAll)
        #expect(map.layout.frames["a1"] == nil && map.selection == ["a"])
        let before = map.document.topics.count
        harness.key(48, "\t")
        let made = try #require(map.typing, "the topic made has the caret")
        #expect(map.document.topics[made]?.parent == "a", "under the topic that showed selected")
        #expect(map.layout.frames[made] != nil && map.visibleMap.intersects(harness.frame(made)), "and in sight")
        // A second Tab is the title's, which keeps the topic to hold a child
        // of its own: nothing is made where it cannot be seen.
        let again = harness.key(48, "\t")
        #expect(!again && map.document.topics.count == before + 1)
        #expect(MindMapDocument(json: map.jsonToSave)?.topics.count == before, "and no empty topic is saved")
        harness.press(#selector(NSResponder.cancelOperation(_:)))
        #expect(map.document.topics.count == before && map.selection == ["a"])
        map.undo()
        #expect(map.document.topics["a"]?.folded == false && !map.canUndo, "only Fold All is left to undo")
    }

    @Test func severalHiddenDescendantsOfOneFoldedTopicLeaveItSelectedOnce() throws {
        let harness = MapHarness(nestedMap)
        defer { harness.window.close() }
        let map = harness.map
        map.select(["a1", "a11", "a2", "b"])
        map.change { $0.setFolded(["a"], true) }
        #expect(map.selection == ["a", "b"])
        #expect(map.selectionInOrder == ["b", "a"], "what stays selected keeps its place, and what takes a place comes after")
        // Selecting what does not show selects what shows in its place.
        map.select(["a11"])
        #expect(map.selection == ["a"])
        // A floating topic's own are its to stand for.
        map.change { $0.setFolded(["f"], true) }
        map.select(["f1", "d"])
        #expect(map.selection == ["f", "d"])
        // With a branch shown alone, what is left out has no ancestor that
        // shows, and is not selected.
        map.change { $0.unfoldAll() }
        map.select(["a11", "b", "f1"])
        map.showBranch("a")
        #expect(map.selection == ["a11"])
        map.showBranch("a1")
        map.select(["a11"])
        map.showWholeMap()
        #expect(map.selection == ["a11"])
    }

    @Test func undoAndRedoLeaveSelectedOnlyWhatShows() throws {
        let harness = MapHarness(nestedMap)
        defer { harness.window.close() }
        let map = harness.map
        map.change { $0.setFolded(["a"], true) }
        map.change { $0.setFolded(["a"], false) }
        map.select(["a1", "a2"])
        // An undo that folds what was selected out of sight.
        map.undo()
        #expect(map.layout.frames["a1"] == nil && map.selection == ["a"])
        map.redo()
        #expect(map.selection == ["a"])
        // An undo that takes away what was selected: its nearest ancestor
        // that shows is selected in its place.
        map.select(["b"])
        harness.key(48, "\t")
        let made = try #require(map.typing)
        harness.type("x")
        harness.press(#selector(NSResponder.cancelOperation(_:)))
        #expect(map.selection == [made])
        map.undo()
        #expect(map.document.topics[made] == nil && map.selection == ["b"])
        // And a redo that brings it back leaves the selection where it is.
        map.redo()
        #expect(map.document.topics[made] != nil && map.selection == ["b"])
    }

    @Test func aTopicThatCouldNotBeGivenTheCaretIsNotLeftBehind() throws {
        let harness = MapHarness(nestedMap)
        defer { harness.window.close() }
        let map = harness.map
        map.change { $0.setFolded(["a"], true) }
        map.select(["b"])
        let before = map.document
        let changes = harness.changes
        // A topic made where it cannot be seen: under one that is folded away.
        map.addTopic { $0.addChild(of: "a11", newID: { "unseen" }) }
        #expect(map.typing == nil)
        #expect(map.document == before, "the map is put back as it was")
        #expect(map.selection == ["b"], "with what was selected")
        #expect(MindMapDocument(json: map.jsonToSave) == before)
        // Nothing of it is left to undo.
        map.undo()
        #expect(map.document.topics["a"]?.folded == false, "the step before it is the one undone")
        #expect(harness.changes > changes)
    }

    @Test func theCommandsSayWhenTheyCanBeDone() throws {
        let harness = MapHarness(tripMap())
        let map = harness.map
        map.select(["c"])
        #expect(map.canPerform(.addChild) && map.canPerform(.addSibling) && !map.canPerform(.addParent))
        #expect(!map.canPerform(.delete) && !map.canPerform(.deleteTopicOnly) && !map.canPerform(.fold))
        map.select(["s"])
        #expect(map.canPerform(.addChild) && !map.canPerform(.addSibling) && !map.canPerform(.addParent))
        map.select(["a"])
        #expect(map.canPerform(.fold) && map.canPerform(.moveDown) && !map.canPerform(.moveUp))
        map.select(["bb"])
        #expect(map.canPerform(.editTitle) && map.canPerform(.delete) && !map.canPerform(.addChild))
        #expect(map.canPerform(.selectAll) && map.canPerform(.zoomIn) && !map.canPerform(.copy) && !map.canPerform(.boundary))
        map.isEditable = false
        #expect(!map.canPerform(.editTitle) && !map.canPerform(.foldAll) && map.canPerform(.zoomToFit))
    }
}
