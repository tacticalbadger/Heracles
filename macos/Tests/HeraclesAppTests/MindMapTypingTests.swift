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
        // Nor in a topic that has one already: the brackets stay words.
        harness.press(escapeKey)
        harness.key(36, "\r", .command)
        for _ in 0..<4 { harness.press(#selector(NSResponder.deleteBackward(_:))) }
        harness.type("[] ")
        #expect(harness.title(made) == "[] " && harness.map.document.topics[made]?.check == .todo)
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
        // Shift-Command-Z with nothing to redo in a title ends the typing
        // and redoes the map's step, while nothing has been typed since
        // the caret arrived.
        map.select(["b"])
        harness.key(36, "\r", .command)
        harness.commandZ(shift: true)
        #expect(map.document.topics["a"]?.folded == true && map.typing == nil)
        #expect(harness.window.firstResponder === map.canvas)
        // The Edit menu's Redo says so too.
        map.undo()
        map.select(["b"])
        harness.key(36, "\r", .command)
        let redo = NSMenuItem(title: "Redo", action: #selector(TopicTextView.redo(_:)), keyEquivalent: "")
        #expect(map.textView.validateUserInterfaceItem(redo))
        // Once something is typed, the map's redo is gone: it would write over it.
        harness.type("x")
        #expect(!map.textView.validateUserInterfaceItem(redo))
    }

    @Test func shiftCommandZWithNothingToRedoLeavesTheCaretAndTheNewTopic() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        harness.key(48, "\t")
        let made = try #require(map.typing)
        harness.commandZ(shift: true)
        map.redo()
        #expect(map.typing == made && map.document.topics[made] != nil)
        #expect(harness.window.firstResponder === map.textView)
        // Nor in an old title, after typing.
        let old = typing(in: "b")
        old.type("x")
        old.commandZ(shift: true)
        old.map.redo()
        #expect(old.map.typing == "b" && old.title("b") == "bx")
        #expect(old.window.firstResponder === old.map.textView)
    }

    @Test func commandZWithNothingToUndoLeavesTheCaret() throws {
        let harness = typing(in: "b")
        let map = harness.map
        #expect(!map.canUndo)
        harness.commandZ()
        map.undo()
        #expect(map.typing == "b" && harness.window.firstResponder === map.textView)
        // Its title typed in and undone again is nothing left to undo.
        harness.type("x")
        harness.commandZ()
        #expect(harness.title("b") == "b")
        harness.commandZ()
        #expect(map.typing == "b" && harness.window.firstResponder === map.textView)
    }

    /// What the Edit menu offers, what `canPerform` says, and what the key
    /// does agree, in each of six states.
    @Test func theMenuTheCommandsAndTheKeysAgreeOnUndoAndRedo() throws {
        let states: [(String, (MapHarness) -> Void)] = [
            ("no caret, no history", { _ in }),
            ("no caret, history both ways", { harness in
                harness.map.change { $0.setFolded(["a"], true) }
                harness.map.change { $0.setTitle("d", MindMapDocument.inline("D")) }
                harness.map.undo()
            }),
            ("an old title untouched", { harness in
                harness.map.change { $0.setFolded(["a"], true) }
                harness.map.change { $0.setTitle("d", MindMapDocument.inline("D")) }
                harness.map.undo()
                harness.map.select(["b"])
                harness.key(36, "\r", .command)
            }),
            ("an old title typed in", { harness in
                harness.map.select(["b"])
                harness.key(36, "\r", .command)
                harness.type("x")
            }),
            ("a new topic empty", { harness in
                harness.map.select(["b"])
                harness.key(48, "\t")
            }),
            ("a new topic typed in", { harness in
                harness.map.select(["b"])
                harness.key(48, "\t")
                harness.type("A")
            }),
        ]
        for (name, make) in states {
            for redo in [false, true] {
                let harness = MapHarness(treeMap)
                make(harness)
                let map = harness.map
                let command: MapCommand = redo ? .redo : .undo
                let offered: Bool
                if map.typing != nil {
                    let item = NSMenuItem(title: "", action: redo ? #selector(TopicTextView.redo(_:)) : #selector(TopicTextView.undo(_:)),
                                          keyEquivalent: "")
                    offered = map.textView.validateUserInterfaceItem(item)
                } else {
                    let item = NSMenuItem(title: "", action: redo ? #selector(MindMapCanvasView.redo(_:)) : #selector(MindMapCanvasView.undo(_:)),
                                          keyEquivalent: "")
                    offered = map.canvas.validateUserInterfaceItem(item)
                }
                let can = map.canPerform(command)
                let before = (map.document, map.typing, map.textView.string)
                if map.typing != nil {
                    harness.commandZ(shift: redo)
                } else if redo {
                    map.canvas.redo(nil)
                } else {
                    map.canvas.undo(nil)
                }
                let did = before != (map.document, map.typing, map.textView.string)
                #expect(offered == can && can == did, "\(name), \(redo ? "redo" : "undo"): menu \(offered), command \(can), key \(did)")
            }
        }
    }

    @Test func undoFromTheMenuWhileTypingDoesWhatCommandZDoes() throws {
        let harness = MapHarness(newMap)
        let map = harness.map
        map.select(["c"])
        harness.key(48, "\t")
        let a = try #require(map.typing)
        harness.type("A")
        harness.press(returnKey)
        #expect(harness.children("c").count == 2)
        map.perform(.undo)
        #expect(harness.children("c") == [a], "only the empty topic is taken away")
        #expect(harness.title(a) == "A" && map.selection == [a] && map.typing == nil)
        map.perform(.undo)
        #expect(harness.children("c").isEmpty, "A goes with its title, as one step")
        // In an old title the title's own history comes first, as it does for Command-Z.
        let old = typing(in: "b")
        old.type("x")
        old.map.perform(.undo)
        #expect(old.title("b") == "b" && old.map.typing == "b")
        // With nothing left to undo anywhere, Undo does nothing, by any route.
        #expect(!old.map.canPerform(.undo))
        old.map.undo()
        #expect(old.map.typing == "b" && old.title("b") == "b")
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

    @Test func aFreshMapHasTheCaretInItsCentreOnceItsCanvasIsInAWindow() throws {
        _ = NSApplication.shared
        let map = MindMapController()
        let fresh = MindMapDocument(newID: MindMapDocument.randomID)
        map.load(json: fresh.json)
        // Not yet in a window: the caret is in the centre, and waits for one.
        map.typeInFreshCentre()
        #expect(map.typing == fresh.rootID && map.selection == [fresh.rootID])
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = map.scrollView
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        defer { window.close() }
        #expect(window.firstResponder === map.textView)
        map.textView.insertText("Trip", replacementRange: map.textView.selectedRange())
        #expect(map.document.plainTitle(of: fresh.rootID) == "Trip")

        // Already in a window, the keyboard goes there at once; and not in
        // a map that cannot be changed.
        let harness = MapHarness(MindMapDocument(newID: MindMapDocument.randomID).json)
        harness.map.typeInFreshCentre()
        #expect(harness.map.typing == harness.map.document.rootID && harness.typingIn === harness.map.textView)
        let trashed = MapHarness(MindMapDocument(newID: MindMapDocument.randomID).json)
        trashed.map.isEditable = false
        trashed.map.typeInFreshCentre()
        #expect(trashed.map.typing == nil)
    }

    @Test func aRelationshipsWordsAreTypedWhereTheyAreDrawnAndStayThereWhileTyped() throws {
        let harness = MapHarness(tripMap())
        let map = harness.map
        let relation = try #require(map.document.relations.first { $0.id == "r" })
        let size = try #require(map.relationWordsSize(relation))
        let drawn = try #require(map.layout.wordsBox(of: relation, size: size))
        map.select(["r"])
        harness.key(36, "\r", .command)
        #expect(map.typing == "r")
        let frame = map.textView.frame
        // Centred where the words are drawn, give or take the caret's room.
        #expect(abs(frame.midX - 1 - drawn.midX) < 1 && abs(frame.midY - drawn.midY) < 2)
        harness.type(" and much later, when everything else is done")
        #expect(map.textView.frame.origin == frame.origin, "the text view does not move under the caret")
        harness.press(escapeKey)
        #expect(map.typing == nil && map.typingWordsPlace == nil)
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
        // Another view changed the same title. A view reads another's
        // change only when it has nothing unsaved, so theirs is the later
        // one: it is shown, the caret stays where it was, and nothing is
        // written back, though this view typed since its caret arrived.
        var same = map.document
        same.setTitle("b", MindMapDocument.inline("theirs"))
        let changes = harness.changes
        map.refresh(json: same.json)
        #expect(harness.title("b") == "theirs" && map.textView.string == "theirs")
        #expect(map.typing == "b" && harness.window.firstResponder === map.textView)
        #expect(map.textView.selectedRange() == NSRange(location: 1, length: 0), "the caret stays")
        #expect(harness.changes == changes, "nothing is written back")
        #expect(!map.typingUndoManager.canUndo, "the title's own undo would undo to text that is no longer anyone's")
        // A caret past the end of their title goes to its end.
        map.textView.setSelectedRange(NSRange(location: 6, length: 0))
        var shorter = map.document
        shorter.setTitle("b", MindMapDocument.inline("hi"))
        map.refresh(json: shorter.json)
        #expect(map.textView.string == "hi" && map.textView.selectedRange() == NSRange(location: 2, length: 0))
        harness.press(escapeKey)
        #expect(harness.title("b") == "hi" && !map.canUndo, "nothing was typed since, so ending it is no step")
        // And so with nothing typed here at all.
        map.select(["d"])
        harness.key(36, "\r", .command)
        var third = map.document
        third.setTitle("d", MindMapDocument.inline("Dover"))
        map.refresh(json: third.json)
        #expect(harness.title("d") == "Dover" && map.textView.string == "Dover" && map.typing == "d")
    }

    @Test func aKeystrokeOnItsWaySurvivesAnotherViewsMapReadIn() throws {
        let harness = typing(in: "b")
        defer { harness.window.close() }
        let map = harness.map
        harness.type("x")
        // Another view hands over as the next letter is typed: its map has
        // another title for this topic, and a colour this one has not.
        var theirs = map.document
        theirs.setTitle("b", MindMapDocument.inline("theirs"))
        theirs.update(["d"]) { $0.color = .pink }
        var held: [String] = []
        harness.whenAskedToHandOver = {
            held.append(harness.title("b"))
            if held.count == 1 { map.refresh(json: theirs.json) }
        }
        harness.type("y")
        #expect(held.first == "bx", "a letter typed has the other views hand over before it goes into the map")
        #expect(map.document.topics["d"]?.color == .pink, "their map was read in")
        #expect(harness.title("b") == "bxy" && map.textView.string == "bxy", "and the letter on its way is kept over their title")
        #expect(map.typing == "b" && harness.window.firstResponder === map.textView)
        #expect(map.textView.selectedRange() == NSRange(location: 3, length: 0))
        harness.type("z")
        #expect(harness.title("b") == "bxyz")
        // What was typed since their map was read in is one step.
        harness.press(escapeKey)
        map.undo()
        #expect(harness.title("b") == "theirs" && map.document.topics["d"]?.color == .pink)
        #expect(!map.canUndo)
    }

    @Test func aRelationshipsWordsAndABoundarysTitleBeingTypedGiveWayTheSameWay() throws {
        for (id, old) in [("r", "then"), ("bb", "Later")] {
            let harness = MapHarness(tripMap())
            defer { harness.window.close() }
            let map = harness.map
            map.select([id])
            harness.key(36, "\r", .command)
            harness.type("!")
            #expect(map.typing == id && map.textView.string == old + "!", "\(id)")
            // The caret rests, and another view's later words are read in.
            var theirs = map.document
            theirs.setTitle(id, MindMapDocument.inline("theirs"))
            let changes = harness.changes
            map.refresh(json: theirs.json)
            #expect(map.textView.string == "theirs" && map.typing == id, "\(id): theirs is shown, and the caret stays")
            #expect(harness.changes == changes && !map.typingUndoManager.canUndo, "\(id): nothing is written back")
            // A letter on its way when their map is read in is kept over theirs.
            var again = map.document
            again.setTitle(id, MindMapDocument.inline("again"))
            again.update(["d"]) { $0.color = .pink }
            var asked = false
            harness.whenAskedToHandOver = {
                guard !asked else { return }
                asked = true
                map.refresh(json: again.json)
            }
            map.textView.setSelectedRange(NSRange(location: 6, length: 0))
            harness.type("?")
            #expect(asked && map.document.topics["d"]?.color == .pink, "\(id): their map was read in")
            #expect(map.textView.string == "theirs?" && map.typing == id, "\(id): and the letter was kept")
            let title = id == "r" ? map.document.relations.first?.title : map.document.boundaries.first?.title
            #expect(title.map(MindMapDocument.plainText) == "theirs?", "\(id)")
        }
    }

    // MARK: A title at rest is not on its way

    // What the text view holds and what the map stores are not the same
    // thing letter for letter: a line break typed in bold is bold in the
    // text view and is stored as a break with no marks, and a title
    // written by something else can hold what a text view gives back
    // otherwise. None of it is a keystroke on its way.

    /// The title of `b` in `treeMap` with a letter, a line break and a
    /// letter typed at its end, the caret left there.
    private func aLineBreakTyped(in harness: MapHarness) {
        harness.type("x")
        harness.press(#selector(NSResponder.insertLineBreak(_:)))
        harness.type("y")
    }

    /// Another view's later title for `id` is read in: it is shown, and
    /// nothing is written back.
    private func theirsIsShown(in harness: MapHarness, for id: String, _ what: String) {
        let map = harness.map
        var theirs = map.document
        theirs.setTitle(id, MindMapDocument.inline("theirs"))
        let changes = harness.changes
        map.refresh(json: theirs.json)
        #expect(map.textView.string == "theirs" && harness.title(id) == "theirs" && map.typing == id, "\(what): theirs is shown")
        #expect(harness.changes == changes, "\(what): and nothing is written back")
    }

    @Test(arguments: [TextMark.bold, .italic, .underline, .strike, .code])
    func aTitleWithALineBreakTypedInsideAMarkIsNotOnItsWayAtRest(mark: TextMark) throws {
        let harness = typing(in: "b")
        defer { harness.window.close() }
        let map = harness.map
        #expect(!map.isTitleOnItsWay, "with the caret just arrived")
        map.toggleInTitle(mark)
        aLineBreakTyped(in: harness)
        // The line break carries the mark in the text view, and none as stored.
        let breakStyle = (map.textView.textStorage?.attribute(.editorStyle, at: 2, effectiveRange: nil) as? StyleBox)?.style
        #expect(breakStyle?[mark] == true, "the line break is typed in the mark")
        let stored = try #require(map.document.topics["b"]?.title)
        #expect(stored.map { $0["type"]?.stringValue } == ["text", "text", "hardBreak", "text"])
        #expect(stored[2]["marks"] == nil && stored[1]["marks"] != nil && stored[3]["marks"] != nil)
        #expect(!map.isTitleOnItsWay, "every keystroke is in the map: nothing is on its way")
        theirsIsShown(in: harness, for: "b", "\(mark)")
    }

    @Test func aTitleWithALineBreakTypedInsideALinkIsNotOnItsWayAtRest() throws {
        let link = #"{"type":"mindTitle","content":[{"type":"text","text":"site","marks":[{"type":"link","attrs":{"href":"https://example.com"}}]}]}"#
        let harness = MapHarness(#"{"type":"doc","content":[{"type":"mindTopic","attrs":{"id":"c"}},{"type":"mindTopic","attrs":{"id":"l","parent":"c"},"content":[\#(link)]}]}"#)
        defer { harness.window.close() }
        let map = harness.map
        map.select(["l"])
        harness.key(36, "\r", .command)
        // The caret inside the link, where what is typed carries it on.
        map.textView.setSelectedRange(NSRange(location: 2, length: 0))
        map.updateTypingAttributes()
        harness.press(#selector(NSResponder.insertLineBreak(_:)))
        #expect(map.textView.string == "si\nte")
        #expect(map.textView.textStorage?.attribute(.link, at: 2, effectiveRange: nil) != nil, "the line break is typed in the link")
        let stored = try #require(map.document.topics["l"]?.title)
        #expect(stored.map { $0["type"]?.stringValue } == ["text", "hardBreak", "text"] && stored[1]["marks"] == nil)
        #expect(!map.isTitleOnItsWay)
        theirsIsShown(in: harness, for: "l", "a link")
    }

    @Test func aTitleThatDoesNotComeBackFromTheTextViewAsItIsStoredIsNotOnItsWayAtRest() throws {
        let bold = #"{"type":"bold"}"#, underline = #"{"type":"underline"}"#, italic = #"{"type":"italic"}"#
        // Titles as something else may have written them, each holding
        // something that reading, showing or writing a title changes.
        let titles: [(String, String)] = [
            ("a carriage return in the text", #"{"type":"text","text":"a\rb"}"#),
            ("a line separator in the text", #"{"type":"text","text":"a\u2028b"}"#),
            ("a paragraph separator in the text", #"{"type":"text","text":"a\u2029b"}"#),
            ("an object character that stands for nothing", #"{"type":"text","text":"a\uFFFCb"}"#),
            ("a line break inside a text node", #"{"type":"text","text":"a\nb","marks":[\#(bold)]}"#),
            ("a line break with marks of its own", #"{"type":"text","text":"a"},{"type":"hardBreak","marks":[\#(bold)]},{"type":"text","text":"b"}"#),
            ("only a line break", #"{"type":"hardBreak"}"#),
            ("marks in another order, on two runs", #"{"type":"text","text":"a","marks":[\#(underline),\#(bold)]},{"type":"text","text":"b","marks":[\#(bold),\#(underline)]}"#),
            ("an empty run", #"{"type":"text","text":"","marks":[\#(bold)]},{"type":"text","text":"a"}"#),
            ("marks on white space at the ends", #"{"type":"text","text":" ","marks":[\#(bold)]},{"type":"text","text":"a"},{"type":"text","text":" ","marks":[\#(italic)]}"#),
            ("a link with attributes of its own", #"{"type":"text","text":"a","marks":[{"type":"link","attrs":{"href":"https://example.com","title":"T","target":"_blank"}}]}"#),
            ("two links on one run", #"{"type":"text","text":"a","marks":[{"type":"link","attrs":{"href":"https://one.example"}},{"type":"link","attrs":{"href":"https://two.example"}}]}"#),
            ("a mark and a node this version does not know", #"{"type":"text","text":"a","marks":[{"type":"highlight","attrs":{"color":"red"}}]},{"type":"mention","attrs":{"id":"7"}}"#),
            ("code with another mark", #"{"type":"text","text":"a","marks":[\#(bold),{"type":"code"}]}"#),
        ]
        for (what, title) in titles {
            let json = #"{"type":"doc","content":[{"type":"mindTopic","attrs":{"id":"c"}},{"type":"mindTopic","attrs":{"id":"t","parent":"c"},"content":[{"type":"mindTitle","content":[\#(title)]}]}]}"#
            let harness = MapHarness(json)
            defer { harness.window.close() }
            let map = harness.map
            #expect(map.document.topics["t"]?.title.isEmpty == false, "\(what): the title is read")
            map.select(["t"])
            harness.key(36, "\r", .command)
            #expect(map.typing == "t" && !map.isTitleOnItsWay, "\(what): with the caret just arrived")
            // A letter typed, which puts the text view's title in the map.
            harness.type("z")
            #expect(map.textView.string.hasSuffix("z") && !map.isTitleOnItsWay, "\(what): with a letter typed")
            // The look changed meanwhile, which puts the map's title in the text view again.
            map.change { $0.look = .bold }
            #expect(map.typing == "t" && !map.isTitleOnItsWay, "\(what): with the title put in again")
            theirsIsShown(in: harness, for: "t", what)
        }
    }

    @Test func whatAnInputMethodIsComposingIsKeptOverAnotherViewsTitleOnce() throws {
        let harness = typing(in: "b")
        defer { harness.window.close() }
        let map = harness.map
        let view = try #require(harness.typingIn)
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(view.hasMarkedText() && view.string == "bか")
        // Their title is read in. What is being composed is not in this
        // view's map yet, here: it is on its way, and is kept.
        var theirs = map.document
        theirs.setTitle("b", MindMapDocument.inline("theirs"))
        map.refresh(json: theirs.json)
        #expect(view.hasMarkedText(), "the composition is not broken into")
        #expect(harness.title("b") == "bか" && view.string == "bか")
        // Now it is in the map, and nothing more is typed. It is kept over
        // the next title read in once, as a keystroke on its way is.
        var again = map.document
        again.setTitle("b", MindMapDocument.inline("theirs again"))
        map.refresh(json: again.json)
        #expect(view.hasMarkedText() && harness.title("b") == "bか" && view.string == "bか")
        // Left as it is, it gives way to the one after: two compositions
        // at rest in two views cannot write over each other for ever.
        var last = map.document
        last.setTitle("b", MindMapDocument.inline("the last"))
        let changes = harness.changes
        map.refresh(json: last.json)
        #expect(!view.hasMarkedText() && view.string == "the last" && harness.title("b") == "the last")
        #expect(harness.changes == changes && map.typing == "b", "and nothing is written back")
        #expect(view.selectedRange() == NSRange(location: 2, length: 0), "the caret stays where it was")
        // A letter typed makes it this view's to keep again.
        view.setSelectedRange(NSRange(location: 8, length: 0))
        view.setMarkedText("き", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        var more = map.document
        more.setTitle("b", MindMapDocument.inline("more"))
        map.refresh(json: more.json)
        #expect(view.hasMarkedText() && view.string == "the lastき" && harness.title("b") == "the lastき")
    }

    @Test func aTopicJustMadeWithTheCaretInItStaysWhenAnotherViewsMapIsReadIn() throws {
        let harness = MapHarness(treeMap)
        defer { harness.window.close() }
        let map = harness.map
        map.select(["b"])
        harness.key(48, "\t")
        let made = try #require(map.typing)
        // Another view's map: it has not got the topic, which is in no
        // save while it has nothing, and it has a colour this one has not.
        var theirs = try #require(MindMapDocument(json: treeMap))
        theirs.update(["d"]) { $0.color = .pink }
        map.refresh(json: theirs.json)
        #expect(map.document.topics["d"]?.color == .pink)
        #expect(map.typing == made && harness.window.firstResponder === map.textView, "the topic and its caret stay")
        #expect(harness.children("b") == [made])
        #expect(MindMapDocument(json: map.jsonToSave)?.topics[made] == nil, "still in no save while it has nothing")
        // Left empty, it goes as it always does, and leaves no step.
        harness.press(escapeKey)
        #expect(map.document.topics[made] == nil && !map.canUndo && map.selection == ["b"])
        #expect(map.document.topics["d"]?.color == .pink)

        // Typed in after their map is read, it and its title are one step.
        harness.key(48, "\t")
        let next = try #require(map.typing)
        theirs.update(["a"]) { $0.color = .teal }
        map.refresh(json: theirs.json)
        harness.type("Ferry")
        harness.press(escapeKey)
        #expect(harness.title(next) == "Ferry" && map.document.topics["a"]?.color == .teal)
        map.undo()
        #expect(map.document.topics[next] == nil && !map.canUndo)

        // With its place gone from their map, there is nowhere to keep it.
        map.select(["d"])
        harness.key(48, "\t")
        let last = try #require(map.typing)
        theirs.remove(["d"])
        map.refresh(json: theirs.json)
        #expect(map.typing == nil && map.document.topics[last] == nil && map.document.topics["d"] == nil)
        #expect(harness.window.firstResponder === map.canvas)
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

    @Test func changingTheLookWhileTypingInANewEmptyTopicLeavesNoEmptyTopicBehind() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        harness.key(48, "\t")
        let made = try #require(map.typing)
        map.change { $0.look = .bold }
        #expect(map.typing == made && map.document.look == .bold)
        harness.press(escapeKey)
        #expect(map.document.topics[made] == nil && map.document.look == .bold)
        map.undo()
        #expect(map.document.topics[made] == nil && map.document.look == .classic, "the look, and no empty topic")
        #expect(!map.canUndo)

        // Ended with a title: the topic and its title are undone first, then the look.
        map.select(["b"])
        harness.key(48, "\t")
        let titled = try #require(map.typing)
        harness.type("x")
        map.change { $0.look = .soft }
        harness.type("y")
        harness.press(escapeKey)
        #expect(harness.title(titled) == "xy")
        map.undo()
        #expect(map.document.topics[titled] == nil && map.document.look == .soft)
        map.undo()
        #expect(map.document.look == .classic && map.document.topics[titled] == nil)
        #expect(!map.canUndo)
    }

    @Test func changingTheShapeWhileTypingKeepsWhatWasTyped() throws {
        let harness = typing(in: "b")
        let map = harness.map
        harness.type("x")
        map.change { $0.update(["c"]) { $0.structure = .org } }
        #expect(map.typing == "b" && map.textView.string == "bx" && harness.title("b") == "bx")
        let box = try #require(map.box(of: "b"))
        let frame = harness.frame("b")
        #expect(map.textView.frame.origin == CGPoint(x: frame.minX + box.text.minX, y: frame.minY + box.text.minY),
                "the text view went with its topic")
        harness.type("y")
        #expect(harness.title("b") == "bxy" && map.document.structure(of: "c") == .org)
    }

    @Test func theArrowKeysInATitleMoveTheCaretAndNotTheSelection() throws {
        let harness = typing(in: "b")
        let map = harness.map
        harness.type("cd")
        harness.press(#selector(NSResponder.moveLeft(_:)))
        harness.press(#selector(NSResponder.moveLeft(_:)))
        #expect(map.textView.selectedRange() == NSRange(location: 1, length: 0))
        harness.type("!")
        #expect(harness.title("b") == "b!cd")
        // Up and down on the one line go to its ends, and never to a sibling.
        harness.press(#selector(NSResponder.moveUp(_:)))
        #expect(map.textView.selectedRange() == NSRange(location: 0, length: 0))
        harness.press(#selector(NSResponder.moveDown(_:)))
        #expect(map.textView.selectedRange() == NSRange(location: 4, length: 0))
        #expect(map.selection == ["b"] && map.typing == "b")
    }

    @Test func aHeldTabOrReturnMakesOneTopic() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        let repeated = harness.keyEvent(48, "\t", [])
        let held = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: harness.window.windowNumber, context: nil,
            characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: true, keyCode: 48)!
        _ = map.keyDown(repeated)
        let made = try #require(map.typing)
        // Repeats reach the text view, which makes nothing of them.
        for _ in 0..<5 { map.textView.keyDown(with: held) }
        let heldReturn = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: harness.window.windowNumber, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: true, keyCode: 36)!
        for _ in 0..<5 { map.textView.keyDown(with: heldReturn) }
        #expect(harness.children("b") == [made] && harness.children(made).isEmpty && map.typing == made)
        // A press that is not a repeat does make one.
        map.textView.keyDown(with: repeated)
        #expect(harness.children(made).count == 1)
        // Nor with no caret.
        harness.press(escapeKey)
        map.select(["d"])
        let used = map.keyDown(held)
        #expect(used)
        #expect(harness.children("d").isEmpty && map.typing == nil)
    }

    @Test func theKeyboardTakenElsewhereEndsTheTyping() throws {
        let harness = typing(in: "b")
        let map = harness.map
        let pane = NSView(frame: harness.window.contentView?.frame ?? .zero)
        let other = KeyboardTaker(frame: NSRect(x: 0, y: 0, width: 50, height: 50))
        harness.window.contentView = pane
        pane.addSubview(map.scrollView)
        pane.addSubview(other)
        harness.window.makeFirstResponder(map.textView)
        #expect(harness.window.firstResponder === map.textView)
        harness.type("x")
        harness.window.makeFirstResponder(other)
        #expect(map.typing == nil && map.textView.isHidden)
        #expect(harness.title("b") == "bx")
        #expect(harness.window.firstResponder === other, "the canvas does not take it back")
        map.undo()
        #expect(harness.title("b") == "b", "the typing was closed as a step")
    }

    @Test func undoWhileTypingKeepsNothingHalfDone() throws {
        let harness = typing(in: "b")
        let map = harness.map
        harness.type("x")
        map.perform(.undo)
        #expect(map.typing == "b" && harness.title("b") == "b", "the title's own history first")
        map.perform(.redo)
        #expect(harness.title("b") == "bx" && map.typing == "b")
        harness.press(escapeKey)
        map.perform(.undo)
        #expect(map.typing == nil && map.textView.isHidden)
        #expect(harness.title("b") == "b", "the typing was one step")
        map.perform(.redo)
        #expect(harness.title("b") == "bx")
        // A topic just made, with its title, goes in one undo.
        map.select(["b"])
        harness.key(48, "\t")
        harness.type("y")
        harness.press(escapeKey)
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

/// A view that takes the keyboard, standing in for another pane.
final class KeyboardTaker: NSView {
    override var acceptsFirstResponder: Bool { true }
}
