import AppKit
import Foundation
import Testing

@testable import HeraclesApp

extension EditorHarness {
    /// The panels the editor asked to have shown, in place of showing them.
    @discardableResult
    func catchPanels() -> PanelsShown {
        let shown = PanelsShown()
        editor.showPanel = { controller, _, _ in shown.all.append(controller) }
        // What is chosen here is not for anyone's preferences.
        editor.emojiMemory = EmojiMemory(defaults: nil)
        return shown
    }

    /// A press of the right mouse button just after the start of a
    /// character of a block's text: where a click would put the caret
    /// before that character.
    func rightClick(_ id: String, before character: Int) -> NSEvent {
        let view = text(id)
        let kept = view.selectedRange()
        editor.withoutTextCallbacks { view.setSelectedRange(NSRange(location: character, length: 0)) }
        let x = view.caretX
        editor.withoutTextCallbacks { view.setSelectedRange(kept) }
        let point = view.convert(NSPoint(x: x + 1, y: view.bounds.midY), to: nil)
        return NSEvent.mouseEvent(
            with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    /// The menu a right-click there brings up, as the text view makes it:
    /// it selects the word under the click before the editor is asked.
    func menu(rightClicking id: String, before character: Int) -> NSMenu? {
        text(id).menu(for: rightClick(id, before: character))
    }
}

@MainActor
final class PanelsShown {
    var all: [NSViewController] = []
    var picker: EmojiPickerController? { all.last as? EmojiPickerController }
}

private func choose(_ title: String, in menu: NSMenu?) -> Bool {
    guard let menu, let index = menu.items.firstIndex(where: { $0.title == title }) else { return false }
    menu.performActionForItem(at: index)
    return true
}

@MainActor
struct EditorEmojiTests {
    @Test func theMenuOnTextOffersAnEmojiWithOrWithoutASelection() {
        let harness = EditorHarness(p("a", "Hello world"))
        harness.caret("a", 5)
        var titles = harness.editor.textView(harness.text("a"), menu: NSMenu(), for: harness.key(0), at: 5)?.items.map(\.title) ?? []
        #expect(titles == ["Insert Emoji…", "Copy Link to Block", ""])
        harness.editor.select(.text(block: "a", range: 0..<5))
        titles = harness.editor.textView(harness.text("a"), menu: NSMenu(), for: harness.key(0), at: 0)?.items.map(\.title) ?? []
        // After the marks, which are for the words selected.
        #expect(titles == ["Add Link…", "Bold", "Italic", "Underline", "Strikethrough", "Code", "Insert Emoji…", "Copy Link to Block", ""])
    }

    @Test func itIsOfferedInCodeTooAndNotInANoteThatCannotBeChanged() {
        let harness = EditorHarness(p("a", "Hello"), code("c", "let x"))
        harness.caret("c", 2)
        let inCode = harness.editor.textView(harness.text("c"), menu: NSMenu(), for: harness.key(0), at: 2)?.items.map(\.title) ?? []
        #expect(inCode == ["Insert Emoji…", ""])
        harness.editor.isEditable = false
        let locked = harness.editor.textView(harness.text("a"), menu: NSMenu(), for: harness.key(0), at: 2)?.items.map(\.title) ?? []
        #expect(locked.isEmpty)
    }

    @Test func anEmojiIsTypedWhereItIsPut() {
        let harness = EditorHarness(p("a", "Hello world"), p("b", "Next"))
        harness.caret("b", 0)
        harness.editor.insertEmoji("🎉", in: "a", replacing: 5..<5)
        #expect(harness.outline == "p#a Hello🎉 world\np#b Next")
        // The caret is after it, in that block, with the keyboard.
        #expect(harness.selection == "a|7")
        #expect(harness.focused === harness.text("a"))
        #expect(harness.host.changes == 1)
        harness.type("!")
        #expect(harness.outline == "p#a Hello🎉! world\np#b Next")
    }

    @Test func itReplacesWhatWasSelectedAndIsOneStepToUndo() {
        let harness = EditorHarness(p("a", "Hello world"))
        harness.caret("a", 11)
        harness.type("!")
        harness.editor.insertEmoji("👨‍👩‍👧‍👦", in: "a", replacing: 6..<11)
        #expect(harness.outline == "p#a Hello 👨‍👩‍👧‍👦!")
        harness.type("?")
        harness.editor.undo()
        #expect(harness.outline == "p#a Hello 👨‍👩‍👧‍👦!")
        harness.editor.undo()
        #expect(harness.outline == "p#a Hello world!")
        #expect(harness.selection == "a|6-11")
    }

    @Test func itTakesTheStyleOfTheTextItIsPutIn() {
        let harness = EditorHarness(p("a", "Hello world"))
        harness.editor.select(.text(block: "a", range: 0..<5))
        harness.editor.toggle(.bold)
        harness.editor.insertEmoji("🎉", in: "a", replacing: 3..<3)
        #expect(shape(harness.editor.document.blocks[0].text) == "[b:Hel🎉lo][ world]")
    }

    @Test func nothingIsTypedIntoANoteThatCannotBeChangedOrABlockThatIsGone() {
        let harness = EditorHarness(p("a", "Hello"))
        harness.editor.insertEmoji("🎉", in: "zzz", replacing: 0..<0)
        harness.editor.isEditable = false
        harness.editor.insertEmoji("🎉", in: "a", replacing: 0..<0)
        #expect(harness.outline == "p#a Hello")
        #expect(harness.host.changes == 0)
    }

    @Test func aPlaceBeyondTheTextIsItsEnd() {
        let harness = EditorHarness(p("a", "Hello"))
        harness.editor.insertEmoji("🎉", in: "a", replacing: 40..<44)
        #expect(harness.outline == "p#a Hello🎉")
    }

    @Test func choosingItFromTheMenuAsksWhichAndTypesTheAnswer() throws {
        let harness = EditorHarness(p("a", "Hello world"))
        let shown = harness.catchPanels()
        harness.caret("a", 5)
        let menu = harness.editor.textView(harness.text("a"), menu: NSMenu(), for: harness.key(0), at: 5)
        #expect(choose("Insert Emoji…", in: menu))
        let picker = try #require(shown.picker)
        #expect(picker.purpose == .text)
        #expect(harness.outline == "p#a Hello world")
        picker.choose("🎉")
        #expect(harness.outline == "p#a Hello🎉 world")
        #expect(harness.selection == "a|7")
    }

    @Test func theFormatMenuPutsItAtTheCaretOrOverTheSelection() throws {
        let harness = EditorHarness(p("a", "Hello world"))
        let shown = harness.catchPanels()
        harness.editor.select(.text(block: "a", range: 6..<11))
        harness.editor.apply(.emoji)
        try #require(shown.picker).choose("🌍")
        #expect(harness.outline == "p#a Hello 🌍")
        // With whole blocks selected there is no place for one.
        harness.editor.select(.blocks(["a"]))
        harness.editor.apply(.emoji)
        #expect(shown.all.count == 1)
    }

    @Test func whereAClickedEmojiGoes() {
        // Nothing was selected: where the click was.
        #expect(BlockEditorController.emojiRange(clickedAt: 8, selectedBefore: nil) == 8..<8)
        #expect(BlockEditorController.emojiRange(clickedAt: 8, selectedBefore: NSRange(location: 3, length: 0)) == 8..<8)
        // The click was in what the person had selected, or at either end
        // of it: over the selection, as typing would go.
        #expect(BlockEditorController.emojiRange(clickedAt: 8, selectedBefore: NSRange(location: 6, length: 5)) == 6..<11)
        #expect(BlockEditorController.emojiRange(clickedAt: 6, selectedBefore: NSRange(location: 6, length: 5)) == 6..<11)
        #expect(BlockEditorController.emojiRange(clickedAt: 11, selectedBefore: NSRange(location: 6, length: 5)) == 6..<11)
        // The click was somewhere else: there, and the selection is left.
        #expect(BlockEditorController.emojiRange(clickedAt: 2, selectedBefore: NSRange(location: 6, length: 5)) == 2..<2)
    }

    @Test func aRightClickOnAWordPutsItWhereTheClickWasAndLeavesTheWord() throws {
        let harness = EditorHarness(p("a", "Hello world"))
        let shown = harness.catchPanels()
        harness.caret("a", 0)
        // Between the o and the r of "world". The text view selects the
        // whole word for its own menu items, which nobody asked for.
        let menu = harness.menu(rightClicking: "a", before: 8)
        #expect(choose("Insert Emoji…", in: menu))
        // The word is let go of before the panel opens, so that it does
        // not look as if it were about to be replaced.
        #expect(harness.selection == "a|8")
        try #require(shown.picker).choose("🎉")
        #expect(harness.outline == "p#a Hello wo🎉rld")
        #expect(harness.selection == "a|10")
    }

    @Test func aRightClickInsideWhatWasSelectedReplacesIt() throws {
        let harness = EditorHarness(p("a", "Hello world"))
        let shown = harness.catchPanels()
        harness.editor.select(.text(block: "a", range: 6..<11))
        #expect(choose("Insert Emoji…", in: harness.menu(rightClicking: "a", before: 8)))
        #expect(harness.selection == "a|6-11")
        try #require(shown.picker).choose("🌍")
        #expect(harness.outline == "p#a Hello 🌍")
    }

    @Test func aRightClickAwayFromWhatWasSelectedLeavesIt() throws {
        let harness = EditorHarness(p("a", "Hello world"), p("b", "Second line"))
        let shown = harness.catchPanels()
        harness.editor.select(.text(block: "a", range: 0..<5))
        // In the same block, outside the selection.
        #expect(choose("Insert Emoji…", in: harness.menu(rightClicking: "a", before: 8)))
        try #require(shown.picker).choose("🎉")
        #expect(harness.outline == "p#a Hello wo🎉rld\np#b Second line")
        // In another block, whose own selection was left over from before.
        harness.editor.select(.text(block: "b", range: 0..<6))
        harness.editor.select(.text(block: "a", range: 0..<5))
        #expect(choose("Insert Emoji…", in: harness.menu(rightClicking: "b", before: 3)))
        try #require(shown.picker).choose("🌍")
        #expect(harness.outline == "p#a Hello wo🎉rld\np#b Sec🌍ond line")
    }

    @Test func aCalloutsIconIsChosenFromThePanelToo() throws {
        let harness = EditorHarness(callout("c", [p("a", "Mind the gap")]))
        let shown = harness.catchPanels()
        harness.editor.chooseEmoji(for: "c", from: harness.text("a"))
        let picker = try #require(shown.picker)
        #expect(picker.purpose == .calloutIcon)
        picker.choose("🚧")
        #expect(harness.editor.document.block("c")?.emoji == "🚧")
        // The next panel the editor opens has it among the last chosen.
        #expect(harness.editor.emojiMemory.recent == ["🚧"])
    }
}
