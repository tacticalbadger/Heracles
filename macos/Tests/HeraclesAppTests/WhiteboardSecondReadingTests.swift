import AppKit
import Foundation
import Testing

@testable import HeraclesApp

/// What a second reader of the whiteboard found that no test had: things a
/// mouse meets in its first minutes on a board.
@MainActor
struct WhiteboardSecondReadingTests {
    private func paragraph(_ id: String, _ text: String) -> JSONValue {
        JSONValue(text: #"{"type":"paragraph","attrs":{"blockId":"\#(id)"},"content":[{"type":"text","text":"\#(text)"}]}"#)!
    }

    private func storedFrame(_ harness: BoardHarness, _ id: String) -> CGRect {
        guard case .card(let frame, _, _) = harness.board.document.item(id)?.kind else { return .null }
        return frame
    }

    // MARK: Colour

    @Test func aColourChosenWithNothingSelectedIsForWhatIsMadeNext() throws {
        let harness = BoardHarness([boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100))])
        let before = harness.board.document
        harness.board.tool = .pen
        #expect(harness.board.canPerform(.color(.red)), "the pen's colour is chosen before it draws")
        harness.board.perform(.color(.red))
        #expect(harness.board.color == .red)
        #expect(harness.board.document == before, "nothing on the board is changed")
        #expect(!harness.board.canUndo, "and choosing it is no step")
        harness.drag(from: CGPoint(x: 300, y: 300), to: CGPoint(x: 400, y: 340))
        let stroke = try #require(harness.board.document.items.last)
        guard case .ink(_, _, let color) = stroke.kind else {
            Issue.record("the pen drew no stroke")
            return
        }
        #expect(color == .red)
        // With the sticky note in hand, the colour is the next sticky's.
        harness.board.tool = .sticky
        harness.board.perform(.color(.green))
        #expect(harness.board.stickyColor == .green)
        #expect(harness.board.color == .red, "and not the pen's")
        // No colour is for a card that is there.
        #expect(!harness.board.canPerform(.color(nil)))
    }

    // MARK: A card's sides

    @Test func aCardWidenedByItsSideIsStillAsTallAsItsTextAndNoTaller() {
        let long = String(repeating: "Book the ferry at nine and pack the lantern. ", count: 8)
        let harness = BoardHarness([boardCard("card", 0, 0, text: long, width: 200)])
        harness.click(harness.middle("card"))
        let before = harness.frame("card")
        #expect(storedFrame(harness, "card").height == 0)
        // Its right side, dragged 400 to the right. Command, so that nothing catches it.
        harness.drag(from: CGPoint(x: before.maxX, y: before.midY), to: CGPoint(x: before.maxX + 400, y: before.midY), .command)
        #expect(storedFrame(harness, "card").width == 600)
        #expect(storedFrame(harness, "card").height == 0, "a side sets the width, and the least height is as it was")
        #expect(harness.frame("card").height < before.height, "wider, its text takes fewer lines and the card is shorter")
        // Its left side too.
        let wide = harness.frame("card")
        harness.drag(from: CGPoint(x: wide.minX, y: wide.midY), to: CGPoint(x: wide.minX + 100, y: wide.midY), .command)
        #expect(storedFrame(harness, "card").width == 500)
        #expect(storedFrame(harness, "card").height == 0)
        // Its bottom still sets the least it may be.
        let now = harness.frame("card")
        harness.drag(from: CGPoint(x: now.midX, y: now.maxY), to: CGPoint(x: now.midX, y: now.maxY + 200), .command)
        #expect(storedFrame(harness, "card").height == now.height + 200)
    }

    // MARK: A click in the card being typed in

    @Test func aClickInTheEmptyPartOfTheCardBeingTypedInGoesOnTyping() throws {
        let sticky = BoardItem(
            id: "sticky", kind: .card(frame: CGRect(x: 0, y: 0, width: 200, height: 200), color: .yellow, blocks: [paragraph("p", "Ferry")]))
        let harness = BoardHarness([sticky, boardShape("s", CGRect(x: 400, y: 0, width: 100, height: 100))])
        harness.board.beginEditing("sticky")
        harness.type("!")
        let card = try #require(harness.card("sticky"))
        // The caret is put at the start, so that where the click leaves it can be told.
        card.editor.select(.caret("p", 0))
        // In the card, well below its one line of text.
        harness.click(CGPoint(x: 100, y: 150))
        #expect(harness.board.editingCard == "sticky", "the typing goes on")
        #expect(harness.typingIn != nil, "and the keyboard is still in the card")
        harness.type("?")
        #expect(harness.cardText("sticky") == "Ferry!?", "after the last of its text")
        #expect(harness.board.selection == ["sticky"])
        // A click anywhere else still ends it.
        harness.click(CGPoint(x: 300, y: 500))
        #expect(harness.board.editingCard == nil)
    }

    // MARK: Redo

    @Test func whatIsTypedInACardEndsWhatCouldBeRedone() {
        let harness = BoardHarness([
            boardShape("shape", CGRect(x: 0, y: 300, width: 100, height: 100)),
            boardCard("card", 0, 0, text: "Book the ferry"),
        ])
        harness.board.change { $0.move(["shape"], by: CGSize(width: 50, height: 0)) }
        harness.board.undo()
        #expect(harness.board.canRedo)
        harness.board.beginEditing("card")
        #expect(harness.board.canRedo, "going into a card changes nothing")
        harness.type(" at nine")
        #expect(!harness.board.canRedo, "typing is a change, and what was undone before it is gone")
        #expect(harness.card("card")?.editor.canRedoAnywhere == false, "so Edit ▸ Redo is not offered")
        harness.commandZ(shift: true)
        #expect(harness.cardText("card") == "Book the ferry at nine", "and Shift-Command-Z takes nothing away")
        #expect(harness.frame("shape").minX == 0)
        // Undo still takes the typing back, however many presses its letters are.
        for _ in 0..<12 where harness.cardText("card") != "Book the ferry" { harness.commandZ() }
        #expect(harness.cardText("card") == "Book the ferry")
        #expect(harness.frame("shape").minX == 0)
    }

    // MARK: An arrow's heads

    @Test func anArrowsHeadsAreChosenForTheArrowsSelected() throws {
        let harness = BoardHarness([
            boardShape("a", CGRect(x: 0, y: 0, width: 100, height: 100)),
            boardShape("b", CGRect(x: 300, y: 0, width: 100, height: 100)),
            boardArrow("ab", .item("a"), .item("b")),
        ])
        func heads() -> BoardHeads? {
            guard case .arrow(_, _, let heads, _) = harness.board.document.item("ab")?.kind else { return nil }
            return heads
        }
        harness.board.select(["a"])
        #expect(!harness.board.canPerform(.heads(.both)), "a shape has no heads")
        harness.board.select(["ab"])
        #expect(harness.board.canPerform(.heads(.both)))
        harness.board.perform(.heads(.both))
        #expect(heads() == .both)
        harness.board.perform(.heads(.none))
        #expect(heads() == BoardHeads.none)
        harness.board.undo()
        #expect(heads() == .both, "each is a step")
        // With a shape selected too, the arrow among them is the one changed.
        harness.board.select(["a", "ab"])
        harness.board.perform(.heads(.end))
        #expect(heads() == .end)
        #expect(harness.frame("a") == CGRect(x: 0, y: 0, width: 100, height: 100))
        // Every command has a name of its own for the menus to ask by.
        #expect(Set(BoardCommand.all.map(\.name)).count == BoardCommand.all.count)
        #expect(BoardCommand.all.contains(.heads(.both)))
    }

    // MARK: Between a page and a board

    private static let friday =
        #"{"type":"doc","content":[{"type":"heading","attrs":{"blockId":"h","level":2},"content":[{"type":"text","text":"Friday"}]},{"type":"taskList","content":[{"type":"taskItem","attrs":{"blockId":"t","checked":true},"content":[{"type":"paragraph","attrs":{"blockId":"p"},"content":[{"type":"text","text":"Book the ferry"}]}]}]}]}"#

    @Test func blocksCopiedFromAPageArePastedOnABoardAsTheBlocksTheyAre() throws {
        let clipboard = BoardHarness.clipboard()
        let page = BlockEditorController()
        page.load(json: Self.friday)
        page.selectAllBlocks()
        #expect(page.copySelection(to: clipboard))
        let harness = BoardHarness([boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100))])
        harness.board.pasteboard = clipboard
        #expect(harness.board.canPerform(.paste))
        harness.board.perform(.paste)
        let made = try #require(harness.board.document.items.last)
        guard case .card(_, _, let blocks) = made.kind else {
            Issue.record("no card was made")
            return
        }
        #expect(blocks.map { $0["type"]?.stringValue } == ["heading", "taskList"], "a heading and a checklist, not lines of Markdown")
        let text = BoardDocument.plainText(of: blocks)
        #expect(text.contains("Friday") && text.contains("Book the ferry"))
        #expect(!text.contains("#") && !text.contains("[x]"))
        // And its editor shows them as what they are.
        let card = try #require(harness.card(made.id))
        #expect(card.editor.document.blocks.first?.kind == .heading)
    }

    @Test func aCardCopiedOnABoardIsPastedInAPageAsItsBlocks() throws {
        let clipboard = BoardHarness.clipboard()
        let blocks = BoardDocument.blocks(ofCardDocument: Self.friday)
        let harness = BoardHarness([
            BoardItem(id: "card", kind: .card(frame: CGRect(x: 0, y: 0, width: 320, height: 0), color: nil, blocks: blocks)),
            boardShape("s", CGRect(x: 0, y: 300, width: 100, height: 100)),
        ])
        harness.board.pasteboard = clipboard
        harness.board.select(["card", "s"])
        harness.board.perform(.copy)
        let page = BlockEditorController()
        page.pasteboard = clipboard
        page.load(json: #"{"type":"doc","content":[{"type":"paragraph","attrs":{"blockId":"first"}}]}"#)
        page.select(.caret("first", 0))
        #expect(page.canPaste(from: clipboard))
        #expect(page.paste(from: clipboard))
        #expect(page.document.blocks.contains { $0.kind == .heading && $0.text.string == "Friday" }, "its heading is a heading in the page")
        // A shape alone is nothing a page takes.
        harness.board.select(["s"])
        harness.board.perform(.copy)
        #expect(!page.canPaste(from: clipboard))
        // And back on a board, a copy of a board's things is still those things.
        harness.board.select(["card", "s"])
        harness.board.perform(.copy)
        harness.board.perform(.paste)
        #expect(harness.board.document.items.count == 4, "a card and a shape, not one card of words")
    }
}
