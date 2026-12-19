import AppKit
import Foundation
import Testing

@testable import HeraclesApp

@MainActor
struct MindMapTypingTests {
    /// A map with the caret in the title of `id`, kept as it was.
    private func typing(in id: String, _ json: String = treeMap) -> MapHarness {
        let harness = MapHarness(json)
        harness.map.select([id])
        harness.key(36, "\r", .command)
        return harness
    }

    private var returnKey: Selector { #selector(NSResponder.insertNewline(_:)) }
    private var tabKey: Selector { #selector(NSResponder.insertTab(_:)) }
    private var escapeKey: Selector { #selector(NSResponder.cancelOperation(_:)) }

    @Test func aRunOfTopicsIsTypedWithReturnBetweenThem() throws {
        let harness = MapHarness(newMap)
        let map = harness.map
        map.select(["c"])
        harness.key(48, "\t")
        harness.type("A")
        harness.press(returnKey)
        harness.type("B")
        harness.press(returnKey)
        harness.type("C")
        harness.press(escapeKey)
        let children = harness.children("c")
        #expect(children.map(harness.title) == ["A", "B", "C"])
        #expect(map.selection == [children[2]])
        #expect(map.typing == nil)
        #expect(harness.window.firstResponder === map.canvas)
        // Each step takes away one topic with its title.
        map.undo()
        #expect(harness.children("c").map(harness.title) == ["A", "B"])
        map.undo()
        #expect(harness.children("c").map(harness.title) == ["A"])
        map.undo()
        #expect(harness.children("c").isEmpty)
        #expect(!map.canUndo)
    }

    @Test func returnInANewTopicLeftEmptyTakesItAwayAndSelectsTheOneBefore() throws {
        let harness = MapHarness(newMap)
        let map = harness.map
        map.select(["c"])
        harness.key(48, "\t")
        harness.type("A")
        harness.press(returnKey)
        #expect(harness.children("c").count == 2)
        harness.press(returnKey)
        let children = harness.children("c")
        #expect(children.map(harness.title) == ["A"], "the empty one is gone, and no other is made")
        #expect(map.selection == [children[0]])
        #expect(map.typing == nil)
        // Undo does not bring the empty topic back: it takes A away.
        map.undo()
        #expect(harness.children("c").isEmpty)
        #expect(!map.canUndo)
        map.redo()
        #expect(harness.children("c").map(harness.title) == ["A"])
    }

    @Test func returnAfterRenamingAnOldTopicOnlyEndsTheTyping() throws {
        let harness = typing(in: "b")
        harness.type("x")
        harness.press(returnKey)
        #expect(harness.map.typing == nil)
        #expect(harness.children("c") == ["a", "b", "d"])
        #expect(harness.title("b") == "bx")
        #expect(harness.map.selection == ["b"])
        harness.map.undo()
        #expect(harness.title("b") == "b")
        #expect(!harness.map.canUndo, "one step")
    }

    @Test func tabWhileTypingAddsAChild() throws {
        let harness = typing(in: "b")
        harness.type("x")
        harness.press(tabKey)
        let child = try #require(harness.children("b").first)
        #expect(harness.map.typing == child)
        #expect(harness.title("b") == "bx")
        harness.type("y")
        harness.press(tabKey)
        let grandchild = try #require(harness.children(child).first)
        #expect(harness.title(child) == "y" && harness.map.typing == grandchild)
    }

    @Test func shiftReturnIsALineBreakInTheTitle() throws {
        let harness = typing(in: "b")
        harness.press(#selector(NSResponder.insertLineBreak(_:)))
        harness.type("c")
        let title = try #require(harness.map.document.topics["b"]?.title)
        #expect(title.map { $0["type"]?.stringValue } == ["text", "hardBreak", "text"])
        #expect(harness.map.typing == "b" && harness.children("c") == ["a", "b", "d"])
        #expect(harness.map.textView.frame.height > harness.map.box(of: "a")?.text.height ?? 0, "two lines")
    }

    @Test func escapeKeepsWhatWasTyped() throws {
        let harness = MapHarness(newMap)
        harness.map.select(["c"])
        harness.key(48, "\t")
        let made = try #require(harness.map.typing)
        harness.type("Pack")
        harness.press(escapeKey)
        #expect(harness.title(made) == "Pack")
        #expect(harness.map.typing == nil && harness.map.selection == [made])
        #expect(harness.map.textView.isHidden)
        #expect(harness.window.firstResponder === harness.map.canvas)
    }

    @Test func deleteInATitleNeverDeletesTheTopic() throws {
        let harness = typing(in: "b")
        for _ in 0..<4 { harness.press(#selector(NSResponder.deleteBackward(_:))) }
        #expect(harness.map.document.topics["b"] != nil)
        #expect(harness.title("b").isEmpty)
        #expect(harness.map.typing == "b")
        // Nor in a topic just made, left empty.
        harness.press(tabKey)
        let made = try #require(harness.map.typing)
        harness.press(#selector(NSResponder.deleteBackward(_:)))
        harness.press(#selector(NSResponder.deleteForward(_:)))
        #expect(harness.map.document.topics[made] != nil && harness.map.typing == made)
        #expect(!harness.map.canPerform(.delete))
    }

    @Test func aSlashOrALetterInATitleIsTyped() throws {
        let harness = typing(in: "b")
        harness.type(" /x a/b")
        #expect(harness.title("b") == "b /x a/b")
        #expect(harness.map.typing == "b" && harness.children("c") == ["a", "b", "d"])
    }

    @Test func returnWhileAnInputMethodIsComposingOnlyConfirms() throws {
        let harness = MapHarness(newMap)
        harness.map.select(["c"])
        harness.key(48, "\t")
        let made = try #require(harness.map.typing)
        let view = try #require(harness.typingIn)
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(view.hasMarkedText())
        harness.press(returnKey)
        #expect(!view.hasMarkedText())
        #expect(harness.map.typing == made)
        #expect(harness.children("c") == [made], "no sibling is made")
        #expect(harness.title(made) == "か")
    }

    @Test func boldIsTypedWithCommandBAndWithTwoStars() throws {
        let harness = MapHarness(newMap)
        harness.map.select(["c"])
        harness.key(48, "\t")
        let made = try #require(harness.map.typing)
        harness.type("a **b** ")
        let used = harness.command("b", 11)
        #expect(used)
        harness.type("c")
        let text = RichText(inline: harness.map.document.topics[made]?.title ?? [])
        #expect(text.string == "a b c")
        #expect(text.has(.bold, in: 2..<3))
        #expect(!text.has(.bold, in: 3..<4), "the closing stars ended it")
        #expect(text.has(.bold, in: 4..<5), "Command-B turned it on for what came next")
        #expect(harness.map.textView.string == "a b c")
        // Selected words take a mark too.
        harness.typingIn?.setSelectedRange(NSRange(location: 0, length: 1))
        harness.command("i", 34)
        let marked = RichText(inline: harness.map.document.topics[made]?.title ?? [])
        #expect(marked.has(.italic, in: 0..<1))
        // Undone in the title, the stars come back as they were typed.
        let starred = typing(in: "b")
        starred.type(" **x*")
        starred.endEvent()
        starred.type("*")
        #expect(starred.title("b") == "b x")
        starred.commandZ()
        #expect(starred.title("b").hasPrefix("b **x*") && starred.map.textView.string == starred.title("b"))
        #expect(starred.map.typing == "b")
    }

    @Test func aWebAddressBecomesALink() throws {
        let harness = typing(in: "b")
        harness.type(" https://example.com ")
        let text = RichText(inline: harness.map.document.topics["b"]?.title ?? [])
        let link = try #require(text.link(at: 3))
        #expect(link.link.href == "https://example.com")
    }

    @Test func squareBracketsAtTheStartGiveACheckbox() throws {
        let harness = MapHarness(newMap)
        harness.map.select(["c"])
        harness.key(48, "\t")
        let made = try #require(harness.map.typing)
        harness.type("[] Pack")
        #expect(harness.title(made) == "Pack")
        #expect(harness.map.document.topics[made]?.check == .todo)
        #expect(harness.map.textView.string == "Pack")
        // Not after anything else.
        let other = typing(in: "b")
        other.type(" [] ")
        #expect(other.title("b") == "b [] " && other.map.document.topics["b"]?.check == nil)
    }

    @Test func theTitleIsInTheDocumentAtEveryKeystroke() throws {
        let harness = typing(in: "b")
        let changes = harness.changes
        harness.type("e")
        #expect(harness.changes == changes + 1)
        #expect(harness.map.json.contains(#""text":"be""#) || harness.map.json.contains(#""text": "be""#))
        harness.type("ach")
        #expect(harness.changes == changes + 4)
        #expect(harness.title("b") == "beach")
        #expect(harness.map.typing == "b")
        #expect(!harness.map.canUndo, "no step while typing")
    }

    @Test func commandZUndoesTheTypingFirstAndThenTheMap() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.change { $0.setFolded(["a"], true) }
        map.select(["b"])
        harness.key(36, "\r", .command)
        harness.type("xy")
        #expect(harness.title("b") == "bxy")
        harness.commandZ()
        #expect(harness.title("b") == "b", "first what was typed")
        #expect(map.typing == "b")
        harness.commandZ(shift: true)
        #expect(harness.title("b") == "bxy", "redone in the title")
        harness.commandZ()
        harness.commandZ()
        #expect(map.typing == nil, "then the typing ends")
        #expect(map.document.topics["a"]?.folded == false, "and the map's step before is undone")
        #expect(harness.title("b") == "b")
        // Shift-Command-Z with nothing to redo in a title does nothing.
        map.select(["b"])
        harness.key(36, "\r", .command)
        harness.commandZ(shift: true)
        #expect(map.document.topics["a"]?.folded == false && map.typing == "b")
    }

    @Test func theTopicBeingTypedInStaysWhereItIsOnTheScreen() throws {
        let harness = typing(in: "b")
        let map = harness.map
        let place = map.textView.convert(CGPoint.zero, to: nil)
        let a = harness.frame("a"), d = harness.frame("d")
        harness.type(String(repeating: " and a long way more", count: 12))
        #expect(map.textView.frame.height > 3 * (map.box(of: "a")?.text.height ?? 0), "the title wraps")
        #expect(harness.frame("a") != a && harness.frame("d") != d, "its siblings moved")
        let now = map.textView.convert(CGPoint.zero, to: nil)
        #expect(abs(now.x - place.x) < 1 && abs(now.y - place.y) < 1)
        // It is as big as the title it holds.
        let box = try #require(map.box(of: "b"))
        #expect(abs(map.textView.frame.height - box.text.height) < 1)
    }

    @Test func theCentresFirstTitleIsToldToTheHost() throws {
        let harness = MapHarness(newMap)
        harness.map.select(["c"])
        harness.key(16, "T")
        harness.type("rip")
        #expect(harness.centreTitles.isEmpty, "when the typing ends")
        harness.press(escapeKey)
        #expect(harness.centreTitles == ["Trip"])
        // Once.
        harness.key(36, "\r", .command)
        for _ in 0..<4 { harness.press(#selector(NSResponder.deleteBackward(_:))) }
        harness.press(escapeKey)
        harness.key(36, "\r", .command)
        harness.type("Holiday")
        harness.press(escapeKey)
        #expect(harness.centreTitles == ["Trip"])
    }

    @Test func aBoundarysTitleAndARelationshipsWordsAreTypedTheSameWay() throws {
        let harness = MapHarness(tripMap())
        let map = harness.map
        let topics = map.document.topics.count
        map.select(["bb"])
        harness.key(36, "\r", .command)
        #expect(map.typing == "bb" && harness.window.firstResponder === map.textView)
        #expect(map.textView.string == "Later")
        let strip = try #require(map.layout.boundaries["bb"])
        #expect(strip.contains(map.textView.frame.origin))
        harness.type("!")
        harness.press(returnKey)
        #expect(map.document.boundaries.first?.title == MindMapDocument.inline("Later!"))
        #expect(map.typing == nil && map.document.topics.count == topics, "Return makes no topic")

        map.select(["r"])
        harness.key(36, "\r", .command)
        #expect(map.typing == "r" && map.textView.string == "then")
        #expect(abs(map.textView.frame.width - 162) < 1)
        harness.type(" soon")
        harness.press(tabKey)
        #expect(map.document.relations.first?.title == MindMapDocument.inline("then soon"))
        #expect(map.typing == nil && map.document.topics.count == topics, "nor does Tab")
        // A letter on a boundary with no title types one, where its strip will be.
        map.change { $0.setTitle("bb", []) }
        map.select(["bb"])
        harness.key(9, "v")
        #expect(map.typing == "bb" && map.document.boundaries.first?.title == MindMapDocument.inline("v"))
        let grown = try #require(map.layout.boundaries["bb"])
        #expect(grown.contains(map.textView.frame.origin))
    }

    // MARK: Review Focus 3: a title with the caret when something else happens

    @Test func aRefreshWhileTypingKeepsTheCaret() throws {
        let harness = typing(in: "b")
        let map = harness.map
        harness.type("x")
        map.textView.setSelectedRange(NSRange(location: 1, length: 0))
        // Another window changed another topic.
        var other = map.document
        other.setTitle("a", MindMapDocument.inline("Alpha"))
        map.refresh(json: other.json)
        #expect(harness.title("a") == "Alpha")
        #expect(map.typing == "b" && harness.window.firstResponder === map.textView)
        #expect(map.textView.selectedRange() == NSRange(location: 1, length: 0))
        #expect(harness.title("b") == "bx")
        // Another window typed into the same topic: this one typed since
        // the caret arrived, so its title wins.
        var same = map.document
        same.setTitle("b", MindMapDocument.inline("theirs"))
        map.refresh(json: same.json)
        #expect(harness.title("b") == "bx" && map.textView.string == "bx")
        harness.press(escapeKey)
        #expect(harness.title("b") == "bx")
        // With nothing typed here since, theirs is taken.
        map.select(["d"])
        harness.key(36, "\r", .command)
        var third = map.document
        third.setTitle("d", MindMapDocument.inline("Dover"))
        map.refresh(json: third.json)
        #expect(harness.title("d") == "Dover" && map.textView.string == "Dover" && map.typing == "d")
    }

    @Test func aRefreshThatDeletesTheTopicBeingTypedInEndsTheTyping() throws {
        let harness = typing(in: "b")
        let map = harness.map
        harness.type("x")
        var other = map.document
        other.remove(["b"])
        let changes = harness.changes
        map.refresh(json: other.json)
        #expect(map.typing == nil)
        #expect(map.textView.isHidden)
        #expect(map.document.topics["b"] == nil, "nothing is written back")
        #expect(harness.changes == changes)
        #expect(harness.window.firstResponder === map.canvas)
    }

    @Test func changingTheLookWhileTypingKeepsWhatWasTyped() throws {
        let harness = typing(in: "b")
        let map = harness.map
        harness.type("x")
        map.change { $0.look = .bold }
        #expect(map.typing == "b" && map.textView.string == "bx")
        #expect(harness.title("b") == "bx")
        harness.type("y")
        #expect(harness.title("b") == "bxy" && map.document.look == .bold)
        harness.press(escapeKey)
        // The typing before the change is a step before it.
        map.undo()
        #expect(map.document.look == .bold && harness.title("b") == "bx")
        map.undo()
        #expect(map.document.look == .classic && harness.title("b") == "bx")
        map.undo()
        #expect(harness.title("b") == "b")
    }

    @Test func undoWhileTypingKeepsNothingHalfDone() throws {
        let harness = typing(in: "b")
        let map = harness.map
        harness.type("x")
        map.perform(.undo)
        #expect(map.typing == nil && map.textView.isHidden)
        #expect(harness.title("b") == "b")
        map.perform(.redo)
        #expect(harness.title("b") == "bx")
        // A topic just made, with its title, goes in one undo.
        map.select(["b"])
        harness.key(48, "\t")
        harness.type("y")
        map.undo()
        #expect(harness.children("b").isEmpty && map.typing == nil)
    }

    @Test func makingTheMapNotEditableEndsTheTyping() throws {
        let harness = typing(in: "b")
        let map = harness.map
        harness.type("x")
        map.isEditable = false
        #expect(map.typing == nil && map.textView.isHidden)
        #expect(harness.title("b") == "bx")
        #expect(harness.window.firstResponder === map.canvas)
        map.select(["b"])
        let used = harness.key(7, "z")
        #expect(!used && map.typing == nil)
    }

    @Test func loadingAnotherMapEndsTheTyping() throws {
        let harness = typing(in: "b")
        harness.type("x")
        harness.map.load(json: tripMap())
        #expect(harness.map.typing == nil && harness.map.textView.isHidden)
        #expect(harness.title("a") == "a")
    }
}
