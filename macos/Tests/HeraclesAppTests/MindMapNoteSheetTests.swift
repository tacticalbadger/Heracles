import AppKit
import Foundation
import Testing

@testable import HeraclesApp

extension MapHarness {
    /// The text view with the keyboard, when the keyboard is in a note's sheet.
    var inNote: BlockTextView? { window.firstResponder as? BlockTextView }

    /// Type, a character at a time, into the note being typed in.
    func typeInNote(_ string: String) {
        for character in string {
            guard let view = inNote else { return }
            view.insertText(String(character), replacementRange: view.selectedRange())
        }
    }

    func pressInNote(_ selector: Selector) {
        inNote?.doCommand(by: selector)
    }

    /// Command-Z, as the keyboard sends it to the note being typed in.
    func commandZInNote(shift: Bool = false) {
        _ = inNote?.performKeyEquivalent(with: keyEvent(6, "z", shift ? [.command, .shift] : [.command]))
    }

    /// A topic's note as plain text, a line for each block.
    func noteText(_ id: String) -> String {
        BoardDocument.plainText(of: map.document.topics[id]?.note ?? [])
    }

    /// A topic's frame, in the floating layer the sheet is in.
    func floatingFrame(_ id: String) -> CGRect {
        map.canvas.convert(frame(id), to: map.floatingView)
    }
}

/// A note of one paragraph.
func noteBlocks(_ text: String) -> [JSONValue] {
    [JSONValue(text: #"{"type":"paragraph","content":[{"type":"text","text":"\#(text)"}]}"#)!]
}

@MainActor
struct MindMapNoteSheetTests {
    private var escapeKey: Selector { #selector(NSResponder.cancelOperation(_:)) }
    private var returnKey: Selector { #selector(NSResponder.insertNewline(_:)) }
    private var tabKey: Selector { #selector(NSResponder.insertTab(_:)) }
    private var deleteKey: Selector { #selector(NSResponder.deleteBackward(_:)) }

    /// `treeMap` with the note of `b` open.
    private func openOnB(_ json: String = treeMap) -> MapHarness {
        let harness = MapHarness(json)
        harness.map.select(["b"])
        harness.map.perform(.note)
        return harness
    }

    /// `treeMap` with notes given to some topics, loaded fresh, so that no
    /// step is left to undo.
    private func withNotes(_ notes: [String: String]) -> String {
        var document = MindMapDocument(json: treeMap, newID: { "x" })!
        for (id, text) in notes { document.update([id]) { $0.note = noteBlocks(text) } }
        return document.json
    }

    @Test func aNoteOpensUnderItsTopicWithTheCaretInIt() throws {
        let harness = openOnB()
        let map = harness.map
        let sheet = try #require(map.noteSheet)
        #expect(sheet.topicID == "b")
        #expect(sheet.superview === map.floatingView)
        #expect(sheet.frame.width == 360)
        let topic = harness.floatingFrame("b")
        #expect(abs(sheet.frame.minY - (topic.maxY + 6)) <= 1, "6 under the topic, to the nearest point")
        #expect(abs(sheet.frame.minX - topic.minX) <= 1)
        #expect(map.floatingView.bounds.contains(sheet.frame))
        let text = try #require(harness.inNote)
        #expect(text.isDescendant(of: sheet), "the caret is in the note")
        #expect(sheet.editor.isEditable)
        #expect(map.selection == ["b"])
        // A click in it is its own, not the canvas's.
        let middle = map.floatingView.convert(NSPoint(x: sheet.frame.midX, y: sheet.frame.midY), to: map.scrollView.superview)
        let hit = try #require(map.scrollView.hitTest(middle))
        #expect(hit.isDescendant(of: sheet))
        // Nothing opened, nothing changed.
        #expect(harness.changes == 0 && !map.canUndo)

        // With no room below, it sits above its topic.
        map.closeNote()
        let visible = harness.visible
        map.viewport.pan(by: CGSize(width: 0, height: harness.frame("d").maxY + 10 - visible.maxY))
        map.select(["d"])
        map.perform(.note)
        let above = try #require(map.noteSheet)
        #expect(abs(above.frame.maxY - (harness.floatingFrame("d").minY - 6)) <= 1, "6 above the topic")
    }

    @Test func whatIsTypedIsInTheMapAtEveryKeystroke() throws {
        let harness = openOnB()
        let map = harness.map
        #expect(map.box(of: "b")?.noteSign == nil)
        var changes = harness.changes
        for (count, character) in "Ring".enumerated() {
            harness.typeInNote(String(character))
            #expect(harness.noteText("b") == String("Ring".prefix(count + 1)))
            #expect(harness.changes > changes, "the host is told at every keystroke")
            changes = harness.changes
        }
        #expect(map.json.contains("Ring") && map.jsonToSave.contains("Ring"))
        #expect(map.box(of: "b")?.noteSign != nil, "and the topic shows it has a note")
        #expect(!map.canUndo, "with no step until the sheet closes")
        #expect(map.noteSheet != nil)
    }

    @Test func aNoteWithNothingInItIsNoNote() throws {
        let harness = openOnB()
        let map = harness.map
        harness.typeInNote("x")
        #expect(map.document.topics["b"]?.note.isEmpty == false)
        harness.pressInNote(deleteKey)
        #expect(map.document.topics["b"]?.note == [], "one empty paragraph is no note")
        #expect(map.box(of: "b")?.noteSign == nil, "and its sign goes")
        harness.pressInNote(escapeKey)
        #expect(!map.canUndo, "a note left as it was is no step")
    }

    @Test func aTopicJustMadeLivesWhileItsNoteIsOpen() throws {
        // Given nothing in its note, it goes, leaving nothing to undo.
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        harness.key(48, "\t")
        let made = try #require(map.typing)
        harness.type("/note")
        harness.press(returnKey)
        #expect(map.typing == nil)
        #expect(map.noteSheet?.topicID == made, "the sheet opens")
        #expect(map.document.topics[made] != nil && map.selection == [made], "and the topic lives while it is open")
        #expect(MindMapDocument(json: map.jsonToSave, newID: { "x" })?.topics[made] == nil, "saved without it meanwhile")
        harness.pressInNote(escapeKey)
        #expect(map.noteSheet == nil && map.document.topics[made] == nil)
        #expect(map.selection == ["b"] && !map.canUndo)

        // Given a note, it stays, and the topic and its note are one step.
        map.select(["b"])
        harness.key(48, "\t")
        let kept = try #require(map.typing)
        harness.type("/note")
        harness.press(returnKey)
        harness.typeInNote("Call")
        #expect(MindMapDocument(json: map.jsonToSave, newID: { "x" })?.topics[kept] != nil, "saved once it has a note")
        harness.pressInNote(escapeKey)
        #expect(map.document.topics[kept] != nil && harness.noteText(kept) == "Call")
        #expect(map.document.topics[kept]?.title == [])
        map.undo()
        #expect(map.document.topics[kept] == nil)
        #expect(!map.canUndo, "one step")
    }

    @Test func aChecklistAndATableCanBeTypedInANote() throws {
        let harness = openOnB()
        let map = harness.map
        harness.typeInNote("[] ")
        harness.typeInNote("Passports")
        let note = JSONValue.array(map.document.topics["b"]?.note ?? []).text
        #expect(note.contains("taskItem") && note.contains("Passports"), "a task: \(note)")
        harness.pressInNote(returnKey)
        harness.pressInNote(returnKey)
        harness.typeInNote("/table")
        let menu = try #require(map.noteSheet).editor.page.slashMenu
        #expect(!menu.isHidden && menu.superview === map.floatingView, "the editor's menu, over the sheet")
        harness.pressInNote(returnKey)
        let withTable = JSONValue.array(map.document.topics["b"]?.note ?? []).text
        #expect(withTable.contains("\"table\""), "a table: \(withTable)")
        #expect(withTable.contains("taskItem"))
    }

    @Test func escapeClosesItAndAClickElsewhereClosesIt() throws {
        let harness = openOnB()
        let map = harness.map
        let sheet = try #require(map.noteSheet)
        // Escape closes the editor's slash menu first.
        harness.typeInNote("/")
        #expect(!sheet.editor.page.slashMenu.isHidden)
        harness.pressInNote(escapeKey)
        #expect(sheet.editor.page.slashMenu.isHidden && map.noteSheet === sheet)
        harness.pressInNote(escapeKey)
        #expect(map.noteSheet == nil && sheet.superview == nil)
        #expect(harness.window.firstResponder === map.canvas, "the map has the keyboard again")
        #expect(map.selection == ["b"])

        // A click elsewhere on the map closes it, keeping what was typed.
        map.perform(.note)
        harness.typeInNote("!")
        harness.click(harness.middle("a"))
        #expect(map.noteSheet == nil)
        #expect(map.selection == ["a"])
        #expect(harness.noteText("b") == "/!")
        // So does a right-click, and a command from the bar.
        map.select(["b"])
        map.perform(.note)
        _ = map.context(at: harness.middle("d"))
        #expect(map.noteSheet == nil)
        map.select(["b"])
        map.perform(.note)
        map.perform(.color(.red))
        #expect(map.noteSheet == nil && map.document.topics["b"]?.color == .red)
        // But not a zoom.
        map.perform(.note)
        map.perform(.zoomIn)
        #expect(map.noteSheet != nil)
        // Nor Note again for the same topic, which does nothing.
        let open = map.noteSheet
        map.perform(.note)
        #expect(map.noteSheet === open)
    }

    @Test func openingAnotherClosesTheFirst() throws {
        let harness = MapHarness(withNotes(["a": "Ferry at nine"]))
        let map = harness.map
        map.select(["b"])
        map.perform(.note)
        let first = try #require(map.noteSheet)
        harness.typeInNote("Ring")
        // A press on another topic's note sign opens that one.
        harness.click(try harness.middle(of: \.noteSign, in: "a"))
        let second = try #require(map.noteSheet)
        #expect(second !== first && second.topicID == "a")
        #expect(first.superview == nil)
        #expect(map.selection == ["a"])
        #expect(second.editor.document.blocks.map(\.text.string) == ["Ferry at nine"])
        #expect(harness.inNote?.isDescendant(of: second) == true)
        #expect(harness.noteText("b") == "Ring" && map.canUndo, "the first was kept, as a step")
        map.openNote(of: "b")
        #expect(map.noteSheet?.topicID == "b" && second.superview == nil)
    }

    @Test func allThatWasTypedInOneVisitIsOneStep() throws {
        let harness = openOnB()
        let map = harness.map
        harness.typeInNote("Ring")
        harness.pressInNote(returnKey)
        harness.typeInNote("first")
        harness.pressInNote(escapeKey)
        #expect(harness.noteText("b") == "Ring\nfirst")
        #expect(map.canUndo)
        map.undo()
        #expect(map.document.topics["b"]?.note == [], "one step takes all of it back")
        #expect(!map.canUndo)
        map.redo()
        #expect(harness.noteText("b") == "Ring\nfirst")
    }

    @Test func commandZUndoesInTheNoteAndThenTheMap() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        map.perform(.checkbox)
        map.perform(.note)
        #expect(map.canPerform(.undo))
        harness.typeInNote("!")
        #expect(map.canUndoNow && map.canPerform(.undo))
        harness.commandZInNote()
        #expect(map.document.topics["b"]?.note == [], "first what was typed in the note")
        #expect(map.noteSheet != nil && map.document.topics["b"]?.check == .todo)
        harness.commandZInNote()
        #expect(map.noteSheet == nil, "then the note closes")
        #expect(map.document.topics["b"]?.check == nil, "and the map's step before is undone")
        #expect(!map.canUndo)
        // Nothing left: once more does nothing.
        #expect(!map.canUndoNow)
        map.perform(.undo)
        #expect(map.document.topics["b"]?.check == nil)

        // The bar's Undo is the same: the note's own first.
        map.perform(.redo)
        #expect(map.document.topics["b"]?.check == .todo)
        map.select(["b"])
        map.perform(.note)
        harness.typeInNote("?")
        map.perform(.undo)
        #expect(map.noteSheet != nil && map.document.topics["b"]?.note == [])
        #expect(map.canRedoNow)
        map.perform(.redo)
        #expect(harness.noteText("b") == "?" && map.noteSheet != nil)
    }

    @Test func returnTabDeleteAndLettersInANoteAreTheNotes() throws {
        let harness = openOnB()
        let map = harness.map
        let topics = map.document.topics.mapValues(\.title)
        func changesTheNote(_ what: String, _ act: () -> Void) {
            let before = map.document.topics["b"]?.note
            act()
            #expect(map.document.topics["b"]?.note != before, "\(what) changes the note")
            #expect(map.document.topics.mapValues(\.title) == topics, "\(what) adds, removes and renames no topic")
            #expect(map.noteSheet != nil && map.typing == nil)
        }
        changesTheNote("a list") { harness.typeInNote("- one") }
        changesTheNote("letters") { harness.inNote?.keyDown(with: harness.keyEvent(12, "q", [])) }
        changesTheNote("Return") { harness.inNote?.keyDown(with: harness.keyEvent(36, "\r", [])) }
        changesTheNote("more letters") { harness.typeInNote("two") }
        changesTheNote("Tab") { harness.inNote?.keyDown(with: harness.keyEvent(48, "\t", [])) }
        changesTheNote("Delete") { harness.inNote?.keyDown(with: harness.keyEvent(51, "\u{7F}", [])) }
        // Whatever the editor leaves unhandled goes up from it, and the
        // canvas is not on that way: no key in the note reaches the map.
        var responder: NSResponder? = harness.inNote
        while let next = responder {
            #expect(next !== map.canvas)
            responder = next.nextResponder
        }
    }

    @Test func aRefreshThatChangesAnotherTopicKeepsTheSheetOpen() throws {
        let harness = openOnB()
        let map = harness.map
        let sheet = try #require(map.noteSheet)
        harness.typeInNote("Ring")
        let text = try #require(harness.inNote)
        var theirs = map.document
        theirs.update(["d"]) { $0.color = .pink }
        let refreshed = map.refresh(json: theirs.json)
        #expect(refreshed)
        #expect(map.document.topics["d"]?.color == .pink, "read in")
        #expect(map.noteSheet === sheet && harness.inNote === text, "the sheet and its caret stay")
        #expect(text.selectedRange() == NSRange(location: 4, length: 0))
        harness.typeInNote("!")
        #expect(harness.noteText("b") == "Ring!")

        // Another view changed the same note. A view reads another's change
        // only when it has nothing unsaved, so theirs is the later one: it
        // is shown and nothing is written back, though this sheet was
        // typed in since it opened.
        var later = map.document
        later.update(["b"]) { $0.note = noteBlocks("Later") }
        let changes = harness.changes
        map.refresh(json: later.json)
        #expect(harness.noteText("b") == "Later" && map.noteSheet === sheet)
        #expect(sheet.editor.document.blocks.map(\.text.string) == ["Later"])
        #expect(harness.changes == changes, "nothing is written back")
        #expect(harness.inNote?.isDescendant(of: sheet) == true, "the keyboard stays in the note")

        // And so with a sheet not typed in at all.
        map.closeNote()
        map.perform(.note)
        let fresh = try #require(map.noteSheet)
        var newer = map.document
        newer.update(["b"]) { $0.note = noteBlocks("Newer") }
        map.refresh(json: newer.json)
        #expect(harness.noteText("b") == "Newer")
        #expect(fresh.editor.document.blocks.map(\.text.string) == ["Newer"])
        #expect(map.noteSheet === fresh && harness.inNote?.isDescendant(of: fresh) == true)
    }

    @Test func aKeystrokeOnItsWayInANoteSurvivesAnotherViewsMapReadIn() throws {
        let harness = openOnB()
        defer { harness.window.close() }
        let map = harness.map
        let sheet = try #require(map.noteSheet)
        harness.typeInNote("Ring")
        // Another view hands over as the next letter is typed: its map has
        // another note for this topic, and a colour this one has not.
        var theirs = map.document
        theirs.update(["b"]) { $0.note = noteBlocks("Theirs") }
        theirs.update(["d"]) { $0.color = .pink }
        var held: [String] = []
        harness.whenAskedToHandOver = {
            held.append(harness.noteText("b"))
            if held.count == 1 { map.refresh(json: theirs.json) }
        }
        harness.typeInNote("!")
        #expect(held.first == "Ring", "a letter typed in a note has the other views hand over before it goes into the map")
        #expect(map.document.topics["d"]?.color == .pink, "their map was read in")
        #expect(harness.noteText("b") == "Ring!", "and the letter on its way is kept over their note")
        #expect(map.noteSheet === sheet && harness.inNote?.isDescendant(of: sheet) == true)
        harness.typeInNote("?")
        #expect(harness.noteText("b") == "Ring!?")
        // What was typed since their map was read in is one step.
        harness.pressInNote(escapeKey)
        map.undo()
        #expect(harness.noteText("b") == "Theirs" && !map.canUndo)
    }

    @Test func aRefreshThatRemovesItsTopicClosesIt() throws {
        let harness = openOnB()
        let map = harness.map
        let sheet = try #require(map.noteSheet)
        harness.typeInNote("Ring")
        let changes = harness.changes
        var theirs = MindMapDocument(json: treeMap, newID: { "x" })!
        theirs.remove(["b"])
        map.refresh(json: theirs.json)
        #expect(map.noteSheet == nil && sheet.superview == nil)
        #expect(map.document.topics["b"] == nil, "nothing is written")
        #expect(harness.changes == changes && !map.canUndo)
        #expect(harness.window.firstResponder === map.canvas)
    }

    @Test func theSheetFollowsItsTopicWhenTheCanvasScrollsAndStaysItsOwnSizeWhenItZooms() async throws {
        let harness = openOnB()
        let map = harness.map
        let sheet = try #require(map.noteSheet)
        let size = sheet.frame.size
        let offset = CGPoint(x: sheet.frame.minX - harness.floatingFrame("b").minX, y: sheet.frame.minY - harness.floatingFrame("b").maxY)
        let before = sheet.frame.origin
        map.viewport.pan(by: CGSize(width: 40, height: 30))
        #expect(abs(sheet.frame.minX - (before.x - 40)) <= 1 && abs(sheet.frame.minY - (before.y - 30)) <= 1)
        map.perform(.zoomIn)
        map.perform(.zoomIn)
        #expect(map.zoom > 1.5)
        // A zoom passes through places where the topic is out of view: it
        // is asked only once the zoom is over, and the topic is in sight.
        map.closeNoteIfOutOfSight()
        map.perform(.actualSize)
        map.closeNoteIfOutOfSight()
        map.perform(.zoomIn)
        map.perform(.zoomIn)
        map.closeNoteIfOutOfSight()
        // And the checks the zooms put off have run, and closed nothing.
        #expect(await settle())
        #expect(map.noteSheet === sheet)
        #expect(sheet.frame.size == size, "not magnified")
        let topic = harness.floatingFrame("b")
        #expect(abs(sheet.frame.minY - topic.maxY - offset.y) <= 1 && abs(sheet.frame.minX - topic.minX - offset.x) <= 1,
                "and still under its topic, to the nearest point")
        // A scroll that takes the topic out of sight closes it.
        map.viewport.pan(by: CGSize(width: 5_000, height: 0))
        #expect(await wait { map.noteSheet == nil })
        #expect(sheet.superview == nil)
    }

    private func wait(_ seconds: Double = 60, until done: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !done(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        return done()
    }

    /// Wait until what was put on the main queue before now has run: the
    /// check of where the keyboard went is made one turn after it moved.
    private func settle() async -> Bool {
        var ran = false
        DispatchQueue.main.async { ran = true }
        return await wait { ran }
    }

    /// A plain text view elsewhere in the map's window, to take the keyboard.
    private func elsewhere(in harness: MapHarness) -> NSTextView {
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
        harness.window.contentView?.addSubview(view)
        return view
    }

    @Test func theKeyboardGoingElsewhereInTheWindowClosesTheNote() async throws {
        let harness = openOnB()
        let map = harness.map
        let other = elsewhere(in: harness)
        // Nothing typed: it closes, and is no step.
        harness.window.makeFirstResponder(other)
        #expect(await wait { map.noteSheet == nil })
        #expect(!map.canUndo)
        #expect(harness.window.firstResponder === other, "the keyboard stays where it went")
        // Typed in: one step.
        map.select(["b"])
        map.perform(.note)
        harness.typeInNote("Ring")
        harness.pressInNote(returnKey)
        harness.typeInNote("first")
        harness.window.makeFirstResponder(other)
        #expect(await wait { map.noteSheet == nil })
        #expect(harness.window.firstResponder === other)
        #expect(harness.noteText("b") == "Ring\nfirst")
        map.undo()
        #expect(map.document.topics["b"]?.note == [] && !map.canUndo, "one step")
    }

    @Test func aTopicJustMadeWithAnEmptyNoteGoesWhenTheKeyboardGoesElsewhere() async throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        let other = elsewhere(in: harness)
        map.select(["b"])
        harness.key(48, "\t")
        let made = try #require(map.typing)
        harness.type("/note")
        harness.press(returnKey)
        #expect(map.noteSheet?.topicID == made)
        harness.window.makeFirstResponder(other)
        #expect(await wait { map.noteSheet == nil })
        #expect(map.document.topics[made] == nil && !map.canUndo)
        #expect(harness.window.firstResponder === other)
    }

    @Test func theKeyboardMovingInsideTheNoteOrItsLayerClosesNothing() async throws {
        let harness = openOnB()
        let map = harness.map
        let sheet = try #require(map.noteSheet)
        harness.typeInNote("one")
        harness.pressInNote(returnKey)
        harness.typeInNote("two")
        // Between two blocks of the note.
        let first = try #require(sheet.editor.document.blocks.first?.id)
        sheet.editor.select(.caret(first, 0))
        #expect(harness.inNote === sheet.editor.page.textView(for: first))
        #expect(await settle())
        #expect(map.noteSheet === sheet)
        // A block turned into another kind swaps its text view.
        harness.typeInNote("# ")
        #expect(await settle())
        #expect(map.noteSheet === sheet)
        // A field in the floating layer, as the editor's own may be.
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 100, height: 22))
        map.floatingView.addSubview(field)
        harness.window.makeFirstResponder(field)
        #expect(await settle())
        #expect(map.noteSheet === sheet)
        field.removeFromSuperview()
        // The window holding the keyboard for an instant, and the note's
        // text taking it back.
        sheet.editor.select(.caret(first, 0))
        harness.window.makeFirstResponder(nil)
        sheet.editor.select(.caret(first, 0))
        #expect(await settle())
        #expect(map.noteSheet === sheet)
        // The window losing key: another app, or a panel of its own.
        harness.window.resignKey()
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: harness.window)
        #expect(await settle())
        #expect(map.noteSheet === sheet && harness.inNote != nil)
        // The window left holding the keyboard is outside.
        harness.window.makeFirstResponder(nil)
        #expect(await wait { map.noteSheet == nil })
    }

    /// The note's text, with the caret's block's first five letters selected.
    private func selectFirstWord(in sheet: TopicNoteSheet) throws {
        let block = try #require(sheet.editor.document.blocks.first?.id)
        sheet.editor.select(.text(block: block, range: 0..<5))
    }

    /// The text field in a panel's view.
    private func field(in popover: NSPopover?) -> NSTextField? {
        popover?.contentViewController?.view.subviews.compactMap { $0 as? NSTextField }.first
    }

    @Test func theNotesOwnLinkFieldIsItsOwnAndClosesItself() async throws {
        let harness = openOnB()
        let map = harness.map
        var mapPanels = 0
        map.showPanel = { _, _, _ in mapPanels += 1 }
        let sheet = try #require(map.noteSheet)
        harness.typeInNote("Ferry times")
        try selectFirstWord(in: sheet)
        sheet.editor.editLink()
        let popover = try #require(sheet.editor.popover, "a real popover, the editor's own")
        #expect(popover.isShown)
        #expect(mapPanels == 0 && map.popover == nil, "never the map's panel")
        let address = try #require(field(in: popover))
        address.stringValue = "example.com"
        address.sendAction(address.action, to: address.target)
        #expect(sheet.editor.popover == nil, "applied, it closes itself")
        #expect(await wait { !popover.isShown })
        let note = JSONValue.array(map.document.topics["b"]?.note ?? []).text
        #expect(note.contains("https://example.com"), "and the link is in the note: \(note)")
        #expect(map.noteSheet === sheet)

        // A field left open goes with its note.
        try selectFirstWord(in: sheet)
        sheet.editor.editLink()
        let left = try #require(sheet.editor.popover)
        #expect(left.isShown)
        map.closeNote()
        #expect(sheet.editor.popover == nil)
        #expect(await wait { !left.isShown })
        #expect(mapPanels == 0)
    }

    @Test func theNoteSignIsASwitch() async throws {
        let harness = MapHarness(withNotes(["a": "Ferry at nine", "b": "Ring first"]))
        let map = harness.map
        map.select(["a"])
        map.perform(.note)
        // Another topic's sign moves the sheet.
        harness.click(try harness.middle(of: \.noteSign, in: "b"))
        #expect(map.noteSheet?.topicID == "b")
        // The open note's own sign closes it, and it stays closed.
        harness.click(try harness.middle(of: \.noteSign, in: "b"))
        #expect(map.noteSheet == nil)
        #expect(await settle())
        #expect(map.noteSheet == nil)
        #expect(map.selection == ["b"])
        #expect(harness.window.firstResponder === map.canvas)
        // And again opens it.
        harness.click(try harness.middle(of: \.noteSign, in: "b"))
        #expect(map.noteSheet?.topicID == "b")
    }

    @Test func aLongNoteScrollsInsideASheetNoTallerThanFourTwenty() throws {
        let harness = MapHarness(treeMap, height: 1_200)
        let map = harness.map
        map.select(["b"])
        map.perform(.note)
        let sheet = try #require(map.noteSheet)
        let short = sheet.frame.height
        #expect(short < 80)
        for line in 1...40 {
            harness.typeInNote("Line \(line)")
            harness.pressInNote(returnKey)
        }
        #expect(sheet.frame.height == 420)
        #expect(sheet.scrollView.documentView === sheet.editor.page)
        #expect(sheet.editor.page.frame.height > 420, "the page is as tall as its text")
        #expect(sheet.scrollView.hasVerticalScroller && !sheet.scrollView.hasHorizontalScroller)
        #expect(sheet.frame.width == 360)
        // The caret, at the end, is in sight in the sheet.
        let text = try #require(harness.inNote)
        let caret = text.convert(text.bounds, to: sheet.scrollView.contentView)
        #expect(sheet.scrollView.contentView.bounds.intersects(caret))
        #expect(sheet.scrollView.contentView.bounds.minY > 0, "scrolled down to it")
        // Back to short.
        sheet.editor.selectAllBlocks()
        sheet.editor.deleteSelectedBlocks()
        #expect(sheet.frame.height < 100)
    }

    @Test func aSheetWithNoRoomEitherSideIsCutToTheRoomThereIs() throws {
        let harness = MapHarness(treeMap, height: 500)
        let map = harness.map
        map.select(["b"])
        map.perform(.note)
        let sheet = try #require(map.noteSheet)
        for line in 1...40 {
            harness.typeInNote("Line \(line)")
            harness.pressInNote(returnKey)
        }
        #expect(sheet.frame.height < 420)
        let pane = map.floatingView.convert(map.scrollView.contentView.frame, from: map.scrollView)
        #expect(pane.contains(sheet.frame), "inside the pane, clear of its scrollers")
        #expect(!sheet.frame.intersects(harness.floatingFrame("b")), "and off its topic")
    }

    @Test func aMapThatCannotBeChangedOpensANoteToRead() throws {
        let harness = MapHarness(withNotes(["a": "Ferry at nine"]))
        let map = harness.map
        map.select(["b"])
        map.perform(.note)
        harness.typeInNote("x")
        map.isEditable = false
        #expect(map.noteSheet == nil, "made unchangeable, the note closes")
        #expect(harness.noteText("b") == "x")
        map.select(["b"])
        #expect(map.canPerform(.note), "b has a note now")
        map.select(["d"])
        #expect(!map.canPerform(.note), "nothing to open")
        map.perform(.note)
        #expect(map.noteSheet == nil)
        map.select(["a"])
        map.perform(.note)
        let sheet = try #require(map.noteSheet)
        #expect(!sheet.editor.isEditable)
        harness.typeInNote("zz")
        #expect(harness.noteText("a") == "Ferry at nine", "cannot be changed")
        #expect(harness.changes == 1)
    }

    /// Not a check: pictures of a note open under its topic, for a person
    /// to look at, written only when `HERACLES_MAP_PICTURES` names a folder.
    @Test func picturesOfTheNoteAreWrittenWhenAskedFor() throws {
        guard let folder = ProcessInfo.processInfo.environment["HERACLES_MAP_PICTURES"] else { return }
        func shoot(_ harness: MapHarness, _ name: String) throws {
            let view = harness.map.scrollView
            harness.window.displayIfNeeded()
            let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("note-\(name).png"))
        }
        for (appearance, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            let harness = MapHarness(tripMap())
            harness.window.appearance = NSAppearance(named: appearance)
            let map = harness.map
            map.select(["a1"])
            map.perform(.note)
            harness.typeInNote("# Ferry")
            harness.pressInNote(returnKey)
            harness.typeInNote("[] Passports")
            harness.pressInNote(returnKey)
            harness.typeInNote("Tickets")
            harness.pressInNote(returnKey)
            harness.pressInNote(returnKey)
            harness.typeInNote("Leaves at 07:40 from the north quay.")
            harness.pressInNote(returnKey)
            harness.typeInNote("Be there half an hour before.")
            try shoot(harness, name)
            if name == "light" {
                map.viewport.zoom(to: 2, around: map.layout.frames["a1"].map { CGPoint(x: $0.midX, y: $0.midY) })
                try shoot(harness, "zoom2")
                map.perform(.actualSize)
                for line in 1...30 {
                    harness.pressInNote(returnKey)
                    harness.typeInNote("Another line, number \(line)")
                }
                try shoot(harness, "long")
            }
        }
    }
}
