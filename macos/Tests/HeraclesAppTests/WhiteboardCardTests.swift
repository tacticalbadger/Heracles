import AppKit
import Foundation
import Testing

@testable import HeraclesApp

extension BoardHarness {
    /// The text view with the keyboard, when the keyboard is in a card.
    var typingIn: BlockTextView? { window.firstResponder as? BlockTextView }

    func type(_ string: String) {
        for character in string {
            guard let view = typingIn else { return }
            view.insertText(String(character), replacementRange: view.selectedRange())
        }
    }

    func press(_ selector: Selector) {
        typingIn?.doCommand(by: selector)
    }

    /// Command-Z, as the keyboard sends it to the text being typed in.
    func commandZ(shift: Bool = false) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: shift ? [.command, .shift] : [.command], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "z", charactersIgnoringModifiers: "z", isARepeat: false,
            keyCode: 6)!
        _ = typingIn?.performKeyEquivalent(with: event)
    }

    func cardText(_ id: String) -> String {
        guard case .card(_, _, let blocks) = board.document.item(id)?.kind else { return "" }
        return BoardDocument.plainText(of: blocks)
    }

    func card(_ id: String) -> WhiteboardCardView? { board.view(of: id) as? WhiteboardCardView }
}

@MainActor
struct WhiteboardCardTests {
    private func board() -> BoardHarness {
        BoardHarness([
            boardShape("shape", CGRect(x: 0, y: 300, width: 100, height: 100)),
            boardCard("card", 0, 0, text: "Book the ferry"),
            boardCard("other", 400, 0, text: "Pack the lantern"),
            boardArrow("arrow", .item("card"), .point(CGPoint(x: 160, y: 900))),
        ])
    }

    @Test func aDoubleClickOnACardPutsTheKeyboardInItsText() throws {
        let harness = board()
        let canvas = harness.board.canvas
        let superview = try #require(canvas.superview)
        let inCard = superview.convert(harness.middle("card"), from: canvas)
        #expect(canvas.hitTest(inCard) === canvas, "until then the canvas answers for the card")

        harness.click(harness.middle("card"), clicks: 2)
        #expect(harness.board.editingCard == "card")
        #expect(harness.board.selection == ["card"])
        let typing = try #require(harness.typingIn)
        #expect(typing.isDescendant(of: try #require(harness.card("card"))))
        #expect(harness.card("card")?.editor.isEditable == true)
        #expect(harness.card("other")?.editor.isEditable == false)
        #expect(typing.selectedRange() == NSRange(location: 14, length: 0), "the caret is at the end of the line that was clicked")
        let hit = try #require(canvas.hitTest(inCard))
        #expect(hit !== canvas, "and a click in the card now lands in its text")
        #expect(canvas.hitTest(superview.convert(harness.middle("other"), from: canvas)) === canvas)
    }

    @Test func returnWithOneCardSelectedPutsTheCaretAtItsEnd() {
        let harness = board()
        harness.board.select(["card"])
        #expect(harness.key(36))
        #expect(harness.board.editingCard == "card")
        #expect(harness.typingIn?.selectedRange() == NSRange(location: 14, length: 0))
        // Not with a shape selected, or two cards.
        harness.board.endEditingIfNeeded()
        harness.board.select(["shape"])
        #expect(!harness.key(36))
        harness.board.select(["card", "other"])
        #expect(!harness.key(36))
        #expect(harness.board.editingCard == nil)
    }

    @Test func whatIsTypedIsInTheBoardsJSONAndTheHostIsTold() {
        let harness = board()
        harness.board.beginEditing("card")
        let before = harness.changes
        harness.type(" at nine")
        #expect(harness.cardText("card") == "Book the ferry at nine")
        #expect(harness.board.json.contains("Book the ferry at nine"))
        #expect(harness.changes > before)
    }

    @Test func escapeEndsTheTypingAndLeavesTheCardSelected() {
        let harness = board()
        harness.board.beginEditing("card")
        harness.press(#selector(NSResponder.cancelOperation(_:)))
        #expect(harness.board.editingCard == nil)
        #expect(harness.board.selection == ["card"])
        #expect(harness.window.firstResponder === harness.board.canvas, "the keyboard is the board's again")
        #expect(harness.card("card")?.editor.isEditable == false)
        // And Escape again lets go of the card, as it does of anything selected.
        harness.key(53)
        #expect(harness.board.selection.isEmpty)
    }

    @Test func aClickElsewhereEndsTheTypingToo() {
        let harness = board()
        harness.board.beginEditing("card")
        harness.type("!")
        harness.click(harness.middle("shape"))
        #expect(harness.board.editingCard == nil)
        #expect(harness.board.selection == ["shape"])
        #expect(harness.cardText("card") == "Book the ferry!")
        // Beginning on another card ends the first.
        harness.board.beginEditing("card")
        harness.board.beginEditing("other")
        #expect(harness.board.editingCard == "other")
        #expect(harness.card("card")?.editor.isEditable == false)
        #expect(harness.typingIn?.isDescendant(of: harness.card("other")!) == true)
    }

    @Test func allThatWasTypedIsOneStepOfTheBoardsOnceTheCaretHasLeft() {
        let harness = board()
        #expect(!harness.board.canUndo)
        harness.board.beginEditing("card")
        harness.type(" at nine")
        harness.press(#selector(NSResponder.insertNewline(_:)))
        harness.type("Car and two adults")
        harness.press(#selector(NSResponder.cancelOperation(_:)))
        #expect(harness.cardText("card") == "Book the ferry at nine\nCar and two adults")
        #expect(harness.board.canUndo)

        harness.board.undo()
        #expect(harness.cardText("card") == "Book the ferry", "one step takes all of it back")
        #expect(harness.card("card")?.editor.document.blocks.map(\.text.string) == ["Book the ferry"], "and the card shows it")
        #expect(!harness.board.canUndo)
        harness.board.redo()
        #expect(harness.cardText("card") == "Book the ferry at nine\nCar and two adults")
        #expect(harness.card("card")?.editor.document.blocks.count == 2)
    }

    @Test func leavingACardWithNothingTypedIsNoStep() {
        let harness = board()
        harness.board.beginEditing("card")
        harness.press(#selector(NSResponder.cancelOperation(_:)))
        harness.board.beginEditing("other")
        harness.click(CGPoint(x: 700, y: 700))
        #expect(!harness.board.canUndo)
        #expect(harness.changes == 0)
    }

    @Test func commandZInACardUndoesTheTypingAndThenTheBoard() {
        let harness = board()
        harness.board.select(["card"])
        harness.board.change { $0.move(["card"], by: CGSize(width: 0, height: 100)) }
        harness.board.beginEditing("card")
        harness.type("!")
        #expect(harness.cardText("card") == "Book the ferry!")
        harness.commandZ()
        #expect(harness.cardText("card") == "Book the ferry", "first what was typed in the card")
        #expect(harness.frame("card").minY == 100)
        harness.commandZ()
        #expect(harness.frame("card").minY == 0, "then the board's step before")
        #expect(harness.board.editingCard == "card", "and the card is still being typed in")
        #expect(harness.typingIn != nil)
        harness.commandZ(shift: true)
        #expect(harness.frame("card").minY == 100 || harness.cardText("card") == "Book the ferry!")
    }

    @Test func aLetterTypedInACardDoesNotChangeTheTool() {
        let harness = board()
        harness.board.beginEditing("card")
        harness.type("pvcs")
        #expect(harness.board.tool == .select)
        #expect(harness.cardText("card") == "Book the ferrypvcs")
        #expect(harness.board.document.items.count == 4)
    }

    @Test func deleteInACardDeletesTextAndNotTheCard() {
        let harness = board()
        harness.board.beginEditing("card")
        harness.press(#selector(NSResponder.deleteBackward(_:)))
        harness.press(#selector(NSResponder.deleteBackward(_:)))
        #expect(harness.cardText("card") == "Book the fer")
        #expect(harness.board.document.item("card") != nil)
        // The arrow keys move the caret, not the card.
        harness.press(#selector(NSResponder.moveLeft(_:)))
        #expect(harness.frame("card").origin == .zero)
        // And Select All takes the card's text, not the board's things.
        harness.typingIn?.selectAll(nil)
        #expect(harness.board.selection == ["card"])
    }

    @Test func theCardGrowsAsItIsTypedInAndItsArrowFollows() throws {
        let harness = board()
        let before = harness.frame("card").height
        let end = try #require(harness.board.document.ends(ofArrow: "arrow", harness.board.layout)).from
        harness.board.beginEditing("card")
        for _ in 0..<5 { harness.press(#selector(NSResponder.insertNewline(_:))) }
        #expect(harness.frame("card").height > before + 80)
        #expect(harness.card("card")?.frame.height == harness.frame("card").height)
        let after = try #require(harness.board.document.ends(ofArrow: "arrow", harness.board.layout)).from
        #expect(after.y > end.y + 80)
    }

    @Test func aCardWithNoTextKeepsItsLeastHeight() {
        let harness = BoardHarness([boardCard("sticky", 0, 0, least: 200, color: .yellow)])
        harness.board.beginEditing("sticky")
        harness.type("x")
        #expect(harness.frame("sticky").height == 200)
        #expect(harness.card("sticky")?.frame.height == 200)
        #expect(harness.cardText("sticky") == "x")
    }

    @Test func theSlashMenuIsAboveTheCanvasAndNotMagnified() throws {
        let harness = BoardHarness([boardCard("card", 0, 0, least: 0)])
        harness.board.zoom(to: 2, around: nil)
        harness.board.center(on: CGPoint(x: 160, y: 20))
        harness.board.beginEditing("card")
        harness.type("/")
        let menu = try #require(harness.card("card")).editor.page.slashMenu
        #expect(!menu.isHidden)
        #expect(menu.superview === harness.board.floatingView)
        #expect(menu.frame.width == menu.fittingSize.width)
        #expect(harness.board.floatingView.bounds.contains(menu.frame))
        // A click on it is the menu's, not the canvas's.
        let inMenu = harness.board.floatingView.convert(NSPoint(x: menu.frame.midX, y: menu.frame.midY), to: harness.board.scrollView.superview)
        let hit = harness.board.scrollView.hitTest(inMenu)
        #expect(hit != nil && hit !== harness.board.canvas)
        // Escape closes the menu first, and the typing goes on.
        harness.press(#selector(NSResponder.cancelOperation(_:)))
        #expect(menu.isHidden)
        #expect(harness.board.editingCard == "card")
        harness.press(#selector(NSResponder.cancelOperation(_:)))
        #expect(harness.board.editingCard == nil)
    }

    @Test func aCardMadeByTheToolIsTypedInAtOnce() throws {
        let harness = BoardHarness(#"{"type":"doc"}"#)
        harness.board.tool = .card
        harness.click(CGPoint(x: 100, y: 100))
        let id = try #require(harness.board.document.items.first?.id)
        #expect(harness.board.editingCard == id)
        harness.type("Friday")
        #expect(harness.cardText(id) == "Friday")
        // Made by a double-click on empty canvas, the same.
        harness.board.endEditingIfNeeded()
        harness.click(CGPoint(x: 600, y: 400), clicks: 2)
        #expect(harness.board.editingCard != nil && harness.board.editingCard != id)
        #expect(harness.typingIn != nil)
    }

    @Test func undoWhileTypingThatRemovesTheCardEndsTheTyping() throws {
        let harness = BoardHarness(#"{"type":"doc"}"#)
        harness.board.tool = .sticky
        harness.click(CGPoint(x: 100, y: 100))
        #expect(harness.board.editingCard != nil)
        harness.type("x")
        harness.commandZ()
        #expect(harness.board.document.items.count == 1, "the letter goes first")
        harness.commandZ()
        #expect(harness.board.document.items.isEmpty, "then the card itself")
        #expect(harness.board.editingCard == nil)
        #expect(harness.thingViews.isEmpty)
        #expect(harness.window.firstResponder === harness.board.canvas)
        harness.board.redo()
        #expect(harness.board.document.items.count == 1)
    }

    @Test func aBoardThatCannotBeChangedIsNotTypedIn() {
        let harness = board()
        harness.board.beginEditing("card")
        harness.board.isEditable = false
        #expect(harness.board.editingCard == nil, "what was being typed in stops being")
        harness.click(harness.middle("card"), clicks: 2)
        harness.board.beginEditing("card")
        #expect(harness.board.editingCard == nil)
        #expect(harness.card("card")?.editor.isEditable == false)
    }

    @Test func aClickOnACardThatIsNotBeingTypedInSelectsItAndChangesNothingInIt() throws {
        let harness = BoardHarness([
            BoardItem(id: "list", kind: .card(frame: CGRect(x: 0, y: 0, width: 320, height: 0), color: nil, blocks: [
                JSONValue(text: #"{"type":"taskList","content":[{"type":"taskItem","attrs":{"blockId":"t","checked":false},"content":[{"type":"paragraph","attrs":{"blockId":"p"},"content":[{"type":"text","text":"Book the ferry"}]}]}]}"#)!
            ]))
        ])
        let before = harness.board.document
        // Where the checkbox is: the left of the card's one line.
        harness.click(CGPoint(x: 20, y: 22))
        #expect(harness.board.selection == ["list"])
        #expect(harness.board.document == before, "the box is not ticked by a click that selects")
        #expect(harness.changes == 0)
    }

    @Test func whatIsTypedBeforeAChangeToTheBoardIsAStepOfItsOwn() {
        let harness = board()
        harness.board.beginEditing("card")
        harness.type("!")
        // Something is done to the board while the caret is still in the card.
        harness.board.perform(.color(.pink))
        harness.board.endEditingIfNeeded()
        #expect(harness.board.document.item("card")?.kind.cardColor == .pink)
        harness.board.undo()
        #expect(harness.board.document.item("card")?.kind.cardColor == nil)
        #expect(harness.cardText("card") == "Book the ferry!", "undoing the colour leaves what was typed before it")
        harness.board.undo()
        #expect(harness.cardText("card") == "Book the ferry")
    }
}
