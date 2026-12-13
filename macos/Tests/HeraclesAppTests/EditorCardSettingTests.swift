import AppKit
import Foundation
import Testing

@testable import HeraclesApp

/// A view whose top is its origin, as a canvas and a card are.
final class FlippedTestView: NSView {
    override var isFlipped: Bool { true }
}

/// An editor set up for a card, its page inside a card 320 wide, on a
/// canvas in a scroll view that magnifies, in a window nobody sees.
@MainActor
final class CardEditorHarness {
    let editor: BlockEditorController
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
    let canvas = FlippedTestView(frame: NSRect(x: 0, y: 0, width: 4_000, height: 4_000))
    let card = FlippedTestView(frame: NSRect(x: 100, y: 100, width: 320, height: 10))
    /// Lies over the scroll view and is not magnified with it.
    let floating = FlippedTestView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
    let window: NSWindow
    var heights: [CGFloat] = []
    var escapes = 0
    var takesEscape = true
    var outerUndos = 0
    var outerRedos = 0
    var outerCanUndo = false

    init(_ blocks: Block...) {
        _ = NSApplication.shared
        editor = BlockEditorController(ids: .sequential(), setting: .card)
        window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.1
        scroll.maxMagnification = 4
        scroll.documentView = canvas
        canvas.addSubview(card)
        card.addSubview(editor.page)
        let content = NSView(frame: scroll.frame)
        content.addSubview(scroll)
        content.addSubview(floating)
        window.contentView = content
        editor.onHeight = { [weak self] in self?.heights.append($0) }
        editor.onEscape = { [weak self] in
            self?.escapes += 1
            return self?.takesEscape ?? false
        }
        editor.outerUndo = OuterUndo(
            canUndo: { [weak self] in self?.outerCanUndo ?? false }, undo: { [weak self] in self?.outerUndos += 1 },
            canRedo: { false }, redo: { [weak self] in self?.outerRedos += 1 })
        editor.load(json: EditorDocument(blocks: blocks).json)
        window.layoutIfNeeded()
        editor.page.layoutBlocks()
    }

    var focused: BlockTextView? { window.firstResponder as? BlockTextView }

    func type(_ string: String) {
        for character in string {
            guard let view = focused else { return }
            view.insertText(String(character), replacementRange: view.selectedRange())
        }
    }

    func press(_ selector: Selector) {
        focused?.doCommand(by: selector)
    }

    /// Command-Z, or with Shift its opposite, as the keyboard sends it.
    @discardableResult
    func commandZ(shift: Bool = false) -> Bool {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: shift ? [.command, .shift] : [.command], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "z", charactersIgnoringModifiers: "z", isARepeat: false,
            keyCode: 6)!
        return focused?.performKeyEquivalent(with: event) ?? false
    }
}

@MainActor
struct EditorCardSettingTests {
    @Test func aCardsPageIsAsTallAsItsTextAndNoTaller() {
        let one = CardEditorHarness(p("a", "Pack the lantern"))
        #expect(one.editor.page.superview === one.card)
        #expect(one.editor.page.frame.width == 320)
        #expect(one.editor.page.frame.height < 60, "a line and its margins, though the scroll view is 700 tall")
        #expect(one.editor.page.frame.height > 24)
        #expect(one.heights.last == one.editor.page.frame.height, "whoever sizes the card is told")

        let three = CardEditorHarness(p("a", "One"), p("b", "Two"), p("c", "Three"))
        #expect(three.editor.page.frame.height > one.editor.page.frame.height + 30)
        // A line that wraps makes it taller too.
        let long = CardEditorHarness(p("a", String(repeating: "ferry times and tides ", count: 12)))
        #expect(long.editor.page.frame.height > one.editor.page.frame.height + 30)
    }

    @Test func aCardsTextRunsFromTwelvePointsInToTwelveFromTheOtherSide() throws {
        let harness = CardEditorHarness(p("a", "Pack the lantern"))
        let text = try #require(harness.editor.page.textView(for: "a"))
        let inPage = text.convert(text.bounds, to: harness.editor.page)
        #expect(inPage.minX == 12)
        #expect(inPage.width == 296)
        #expect(inPage.minY == 12, "and twelve from the top")
        #expect(harness.editor.page.frame.height == inPage.maxY + 12, "and from the bottom")
    }

    @Test func aPagesPageIsAsItWas() throws {
        let harness = EditorHarness(p("a", "Pack the lantern"), width: 900)
        #expect(harness.editor.setting == .page)
        #expect(harness.editor.page.superview === harness.editor.scrollView.contentView)
        let text = try #require(harness.editor.page.textView(for: "a"))
        let inPage = text.convert(text.bounds, to: harness.editor.page)
        // A column of 720 in the middle of what the scroll view shows.
        #expect(inPage.minX == ((harness.editor.scrollView.contentSize.width - 720) / 2).rounded())
        #expect(inPage.minX >= 60)
        #expect(inPage.width == 720)
        #expect(harness.editor.page.frame.height >= harness.editor.scrollView.contentSize.height, "never shorter than its pane")
    }

    @Test func itIsTypedInAtHalfSizeTrueSizeAndTwice() {
        let harness = CardEditorHarness(p("a", "Ferry"))
        let height = harness.editor.page.frame.height
        var expected = "Ferry"
        for magnification: CGFloat in [0.5, 1, 2] {
            harness.scroll.magnification = magnification
            harness.editor.select(.caret("a", expected.count))
            #expect(harness.focused?.blockID == "a", "at \(magnification)")
            harness.type("x")
            expected += "x"
            #expect(harness.editor.document.block("a")?.text.string == expected, "at \(magnification)")
            harness.editor.page.layoutBlocks()
            #expect(harness.editor.page.frame.height == height, "its height in its own points does not change with the zoom")
            #expect(harness.editor.page.frame.width == 320)
        }
    }

    @Test func theHandleDoesNotShowInACard() throws {
        let harness = CardEditorHarness(p("a", "Pack the lantern"))
        let frame = try #require(harness.editor.page.frame(of: "a"))
        harness.editor.page.showHandle(at: NSPoint(x: frame.midX, y: frame.midY))
        #expect(harness.editor.page.handleBlock == nil)
        // In a page it does.
        let page = EditorHarness(p("a", "Pack the lantern"))
        let inPage = try #require(page.editor.page.frame(of: "a"))
        page.editor.page.showHandle(at: NSPoint(x: inPage.midX, y: inPage.midY))
        #expect(page.editor.page.handleBlock == "a")
    }

    @Test func theSlashMenuIsPutWhereItIsToldAndNotInThePage() throws {
        let harness = CardEditorHarness(p("a", ""))
        harness.editor.floatingHost = { [floating = harness.floating] in floating }
        harness.scroll.magnification = 2
        // Magnifying keeps the middle of the canvas in place. Back to its
        // corner, where the card is.
        harness.canvas.scroll(.zero)
        harness.editor.select(.caret("a", 0))
        harness.type("/")
        let menu = harness.editor.page.slashMenu
        #expect(!menu.isHidden)
        #expect(menu.superview === harness.floating)
        #expect(harness.floating.bounds.contains(menu.frame), "all of it can be seen and clicked: \(menu.frame)")
        #expect(menu.frame.width == menu.fittingSize.width, "at its own size, whatever the zoom")
        // Under the caret, in the host's coordinates.
        let text = try #require(harness.editor.page.textView(for: "a"))
        let line = text.convert(text.bounds, to: harness.floating)
        #expect(menu.frame.minY >= line.maxY)
        #expect(menu.frame.minY < line.maxY + 20)
        #expect(abs(menu.frame.minX - line.minX) < 40)

        // With nowhere told, it is in the page as it always was.
        let plain = EditorHarness(p("a", ""))
        plain.caret("a", 0)
        plain.type("/")
        #expect(plain.editor.page.slashMenu.superview === plain.editor.page)
        #expect(!plain.editor.page.slashMenu.isHidden)
    }

    @Test func theSlashMenuLeavesWithItsCard() {
        let harness = CardEditorHarness(p("a", ""))
        harness.editor.floatingHost = { [floating = harness.floating] in floating }
        harness.editor.select(.caret("a", 0))
        harness.type("/")
        #expect(harness.floating.subviews.count == 1)
        harness.editor.page.removeFromSuperview()
        #expect(harness.floating.subviews.isEmpty, "nothing of a card that is gone is left over the canvas")
    }

    @Test func escapeIsOfferedAfterTheSlashMenuAndBeforeTheBlock() {
        let harness = CardEditorHarness(p("a", ""))
        harness.editor.select(.caret("a", 0))
        harness.type("/")
        #expect(!harness.editor.page.slashMenu.isHidden)
        harness.press(#selector(NSResponder.cancelOperation(_:)))
        #expect(harness.editor.page.slashMenu.isHidden, "the first Escape closes the menu")
        #expect(harness.escapes == 0)

        harness.press(#selector(NSResponder.cancelOperation(_:)))
        #expect(harness.escapes == 1, "the second is offered to whoever holds the card")
        #expect(harness.editor.selection == .caret("a", 1), "who took it, so the block is not selected")

        // Not taken, it does what it does in a page.
        harness.takesEscape = false
        harness.press(#selector(NSResponder.cancelOperation(_:)))
        #expect(harness.escapes == 2)
        #expect(harness.editor.selection == .blocks(["a"]))
    }

    @Test func undoGoesOutwardWhenTheCardHasNoneOfItsOwn() throws {
        let harness = CardEditorHarness(p("a", "Ferry"))
        harness.editor.select(.caret("a", 5))
        let undo = NSMenuItem(title: "Undo", action: #selector(BlockTextView.undo(_:)), keyEquivalent: "z")
        let view = try #require(harness.focused)
        #expect(!view.validateUserInterfaceItem(undo), "nothing to undo anywhere")
        harness.outerCanUndo = true
        #expect(view.validateUserInterfaceItem(undo), "nothing in the card, something outside it")
        #expect(harness.commandZ())
        #expect(harness.outerUndos == 1)

        harness.type("x")
        #expect(harness.editor.document.block("a")?.text.string == "Ferryx")
        harness.commandZ()
        #expect(harness.editor.document.block("a")?.text.string == "Ferry", "what was typed in the card is undone first")
        #expect(harness.outerUndos == 1)
        harness.commandZ()
        #expect(harness.outerUndos == 2, "and then it goes outward again")
        // Redo comes back the same way: the card's own first.
        harness.commandZ(shift: true)
        #expect(harness.editor.document.block("a")?.text.string == "Ferryx")
        #expect(harness.outerRedos == 0)
        harness.commandZ(shift: true)
        #expect(harness.outerRedos == 1)
    }

    @Test func puttingTheCaretInAVisibleCardDoesNotMoveTheCanvas() {
        let harness = CardEditorHarness(p("a", "Pack the lantern"), p("b", "Book the ferry"))
        harness.card.setFrameSize(NSSize(width: 320, height: harness.editor.page.frame.height))
        let before = harness.scroll.contentView.bounds.origin
        harness.editor.select(.caret("b", 4))
        #expect(harness.scroll.contentView.bounds.origin == before)
        harness.editor.select(.blocks(["a"]))
        #expect(harness.scroll.contentView.bounds.origin == before)
    }

    @Test func aPageEditorHasNoOuterUndoAndAsksNobodyAboutEscape() {
        let harness = EditorHarness(p("a", "Ferry"))
        harness.caret("a", 5)
        harness.press(#selector(NSResponder.cancelOperation(_:)))
        #expect(harness.editor.selection == .blocks(["a"]))
        harness.editor.undo()
        #expect(harness.editor.document.block("a")?.text.string == "Ferry")
    }
}
