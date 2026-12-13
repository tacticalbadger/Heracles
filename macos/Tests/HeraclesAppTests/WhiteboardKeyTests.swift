import AppKit
import Foundation
import Testing

@testable import HeraclesApp

extension BoardHarness {
    /// A key pressed with the canvas holding the keyboard.
    @discardableResult
    func key(_ code: UInt16, _ characters: String = "", _ modifiers: NSEvent.ModifierFlags = []) -> Bool {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        return board.keyDown(event)
    }

    /// A clipboard of the test's own.
    static func clipboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("heracles-board-test-\(UUID().uuidString)"))
    }
}

@MainActor
struct WhiteboardKeyTests {
    private func board() -> BoardHarness {
        BoardHarness([
            boardShape("a", CGRect(x: 0, y: 0, width: 100, height: 100)),
            boardShape("b", CGRect(x: 200, y: 0, width: 100, height: 100)),
            boardCard("card", 400, 300, text: "Book the ferry", width: 200, color: .yellow),
            boardArrow("arrow", .item("a"), .item("b")),
        ])
    }

    @Test func deleteRemovesWhatIsSelectedAndBackspaceToo() {
        let harness = board()
        harness.board.select(["a"])
        #expect(harness.key(51))
        #expect(harness.board.document.items.map(\.id) == ["b", "card", "arrow"])
        #expect(harness.board.selection.isEmpty)
        harness.board.select(["b"])
        #expect(harness.key(117))
        #expect(harness.board.document.items.map(\.id) == ["card", "arrow"])
        harness.board.undo()
        harness.board.undo()
        #expect(harness.board.document.items.count == 4)
        // With nothing selected there is nothing to delete, and no step.
        harness.board.select([])
        let steps = harness.changes
        harness.key(51)
        #expect(harness.changes == steps)
    }

    @Test func theArrowKeysNudgeByOneAndByTenWithShift() {
        let harness = board()
        harness.board.select(["a"])
        harness.key(124)
        harness.key(124)
        harness.key(125, "", .shift)
        harness.key(123)
        harness.key(126)
        #expect(harness.frame("a").origin == CGPoint(x: 1, y: 9))
        harness.board.undo()
        #expect(harness.frame("a").origin == .zero, "presses in a row are one step")
        // Another thing selected is another run.
        harness.board.select(["b"])
        harness.key(124)
        harness.board.select(["a"])
        harness.key(124)
        harness.board.undo()
        #expect(harness.frame("b").minX == 201 && harness.frame("a").minX == 0)
        // With nothing selected the keys are not taken: the canvas scrolls.
        harness.board.select([])
        #expect(!harness.key(124))
    }

    @Test func aLetterChoosesItsTool() {
        let harness = board()
        let tools: [(String, UInt16, BoardTool)] = [
            ("c", 8, .card), ("s", 1, .sticky), ("r", 15, .shape(.rectangle)), ("o", 31, .shape(.ellipse)), ("d", 2, .shape(.diamond)),
            ("a", 0, .arrow), ("p", 35, .pen), ("v", 9, .select),
        ]
        for (letter, code, tool) in tools {
            #expect(harness.key(code, letter))
            #expect(harness.board.tool == tool, "\(letter)")
        }
        // With Command held a letter is a command's, not a tool's.
        #expect(!harness.key(35, "p", .command))
        #expect(harness.board.tool == .select)
        // Escape puts the tool down, and with no tool in hand lets go of what is selected.
        harness.board.tool = .pen
        harness.board.select(["a"])
        harness.key(53)
        #expect(harness.board.tool == .select && harness.board.selection == ["a"])
        harness.key(53)
        #expect(harness.board.selection.isEmpty)
        // A board that cannot be changed has no tools.
        harness.board.isEditable = false
        harness.key(35, "p")
        #expect(harness.board.tool == .select)
    }

    @Test func theBracketsBringToFrontAndSendToBack() {
        let harness = board()
        harness.board.select(["a"])
        harness.key(30, "]")
        #expect(harness.board.document.items.last?.id == "a")
        harness.key(33, "[")
        #expect(harness.board.document.items.first?.id == "a")
        #expect(harness.thingViews.first === harness.board.view(of: "a"))
    }

    @Test func copyAndPastePutACopySixteenDownAndRight() throws {
        let harness = board()
        let clipboard = BoardHarness.clipboard()
        defer { clipboard.releaseGlobally() }
        harness.board.pasteboard = clipboard
        harness.board.select(["a", "b", "arrow", "card"])
        harness.board.perform(.copy)
        #expect(clipboard.string(forType: WhiteboardController.pasteboardType) != nil)
        #expect(clipboard.string(forType: .string) == "Book the ferry", "elsewhere it pastes as the cards' text")
        #expect(harness.board.document.items.count == 4, "copying changes nothing")

        harness.board.perform(.paste)
        #expect(harness.board.document.items.count == 8)
        let pasted = harness.board.selection
        #expect(pasted.count == 4 && pasted.isDisjoint(with: ["a", "b", "arrow", "card"]), "what was pasted is what is selected")
        let shapes = harness.board.document.items.filter { pasted.contains($0.id) }.compactMap { item -> CGRect? in
            if case .shape(let frame, _, _) = item.kind { return frame }
            return nil
        }
        #expect(shapes == [CGRect(x: 16, y: 16, width: 100, height: 100), CGRect(x: 216, y: 16, width: 100, height: 100)])
        // The copies' arrow joins the copies.
        let arrow = try #require(harness.board.document.items.first { pasted.contains($0.id) && $0.kind.isArrow })
        guard case .arrow(.item(let from), .item(let to), _, _) = arrow.kind else {
            Issue.record("the copy of the arrow is on things")
            return
        }
        #expect(pasted.contains(from) && pasted.contains(to))
        // Pasted again, the next copy is further on, not on top of the first.
        harness.board.perform(.paste)
        let second = harness.board.document.items.filter { harness.board.selection.contains($0.id) }.compactMap { item -> CGRect? in
            if case .shape(let frame, _, _) = item.kind { return frame }
            return nil
        }
        #expect(second.first?.origin == CGPoint(x: 32, y: 32))
        harness.board.undo()
        harness.board.undo()
        #expect(harness.board.document.items.count == 4)
    }

    @Test func cutRemovesAndPasteElsewherePutsItInTheMiddleOfWhatIsVisible() {
        let harness = board()
        let clipboard = BoardHarness.clipboard()
        defer { clipboard.releaseGlobally() }
        harness.board.pasteboard = clipboard
        harness.board.select(["a"])
        harness.board.perform(.cut)
        #expect(harness.board.document.item("a") == nil)
        #expect(harness.board.document.item("arrow")?.kind == .arrow(from: .point(CGPoint(x: 100, y: 50)), to: .item("b"), heads: .end, color: .gray))

        let other = BoardHarness(#"{"type":"doc"}"#)
        other.board.pasteboard = clipboard
        #expect(other.board.canPerform(.paste))
        other.board.perform(.paste)
        #expect(other.board.document.items.count == 1)
        let frame = other.frame(other.board.document.items[0].id)
        #expect(abs(frame.midX - other.visible.midX) < 1 && abs(frame.midY - other.visible.midY) < 1)
    }

    @Test func duplicateIsACopyWithoutTheClipboard() {
        let harness = board()
        let clipboard = BoardHarness.clipboard()
        defer { clipboard.releaseGlobally() }
        clipboard.clearContents()
        clipboard.setString("mine", forType: .string)
        harness.board.pasteboard = clipboard
        harness.board.select(["a"])
        harness.board.perform(.duplicate)
        #expect(harness.board.document.items.count == 5)
        #expect(harness.frame(harness.board.selection.first ?? "").origin == CGPoint(x: 16, y: 16))
        #expect(clipboard.string(forType: .string) == "mine", "the clipboard is left as it was")
    }

    @Test func groupAndUngroupAndSelectAll() {
        let harness = board()
        harness.board.perform(.selectAll)
        #expect(harness.board.selection == ["a", "b", "card", "arrow"])
        harness.board.select(["a", "b"])
        harness.board.perform(.group)
        #expect(harness.board.document.item("a")?.group != nil)
        #expect(harness.board.document.item("a")?.group == harness.board.document.item("b")?.group)
        harness.board.select(["a"])
        #expect(harness.board.selection == ["a", "b"])
        harness.board.perform(.ungroup)
        #expect(harness.board.document.item("b")?.group == nil)
        #expect(harness.board.selection == ["a", "b"], "what was a group is still selected")
    }

    @Test func aCommandThatHasNothingToActOnCannotBePerformed() {
        let harness = board()
        let clipboard = BoardHarness.clipboard()
        defer { clipboard.releaseGlobally() }
        clipboard.clearContents()
        harness.board.pasteboard = clipboard
        for command: BoardCommand in [.delete, .duplicate, .copy, .cut, .group, .ungroup, .bringToFront, .sendToBack, .paste, .undo, .redo] {
            #expect(!harness.board.canPerform(command), "\(command)")
        }
        #expect(harness.board.canPerform(.selectAll) && harness.board.canPerform(.zoomIn) && harness.board.canPerform(.tool(.pen)))
        harness.board.select(["a"])
        for command: BoardCommand in [.delete, .duplicate, .copy, .cut, .bringToFront, .sendToBack, .color(.red)] {
            #expect(harness.board.canPerform(command), "\(command)")
        }
        #expect(!harness.board.canPerform(.group), "one thing is no group")
        harness.board.select(["a", "b"])
        #expect(harness.board.canPerform(.group) && !harness.board.canPerform(.ungroup))
        harness.board.perform(.group)
        #expect(!harness.board.canPerform(.group) && harness.board.canPerform(.ungroup), "one group is grouped already")
        #expect(harness.board.canPerform(.undo))
        harness.board.perform(.copy)
        #expect(harness.board.canPerform(.paste))
        // A board that cannot be changed can be copied from, and nothing else.
        harness.board.isEditable = false
        #expect(harness.board.canPerform(.copy) && harness.board.canPerform(.selectAll) && harness.board.canPerform(.zoomToFit))
        for command: BoardCommand in [.delete, .duplicate, .cut, .paste, .ungroup, .bringToFront, .color(.red), .tool(.pen), .undo] {
            #expect(!harness.board.canPerform(command), "\(command)")
        }
        harness.board.perform(.delete)
        #expect(harness.board.document.items.count == 4)
        // An empty board has nothing to select.
        #expect(!BoardHarness(#"{"type":"doc"}"#).board.canPerform(.selectAll))
    }

    @Test func colourSetsTheSelectionAndWhatIsMadeNext() {
        let harness = board()
        harness.board.select(["card"])
        harness.board.perform(.color(.pink))
        #expect(harness.board.document.item("card")?.kind.cardColor == .pink)
        #expect(harness.board.stickyColor == .pink)
        #expect(harness.board.color == .gray, "what a shape is made in is another colour")
        harness.board.select(["a", "arrow"])
        harness.board.perform(.color(.teal))
        #expect(harness.board.color == .teal)
        #expect(harness.board.document.item("a")?.kind == .shape(frame: CGRect(x: 0, y: 0, width: 100, height: 100), shape: .rectangle, color: .teal))
        // No colour is for cards.
        harness.board.select(["card", "a"])
        harness.board.perform(.color(nil))
        #expect(harness.board.document.item("card")?.kind.cardColor == nil)
        #expect(harness.board.stickyColor == .pink && harness.board.color == .teal)
        harness.board.undo()
        #expect(harness.board.document.item("card")?.kind.cardColor == .pink)
    }

    @Test func theEditMenusActionsReachTheBoard() throws {
        let harness = board()
        let clipboard = BoardHarness.clipboard()
        defer { clipboard.releaseGlobally() }
        clipboard.clearContents()
        harness.board.pasteboard = clipboard
        let canvas = harness.board.canvas
        func offered(_ action: Selector) -> Bool {
            canvas.validateUserInterfaceItem(NSMenuItem(title: "", action: action, keyEquivalent: ""))
        }
        #expect(!offered(#selector(NSText.copy(_:))) && !offered(#selector(NSText.paste(_:))) && !offered(#selector(NSText.delete(_:))))
        #expect(offered(#selector(NSResponder.selectAll(_:))))
        canvas.selectAll(nil)
        #expect(harness.board.selection.count == 4)
        #expect(offered(#selector(NSText.copy(_:))) && offered(#selector(NSText.cut(_:))))
        canvas.copy(nil)
        #expect(offered(#selector(NSText.paste(_:))))
        canvas.delete(nil)
        #expect(harness.board.document.items.isEmpty)
        #expect(offered(#selector(WhiteboardCanvasView.undo(_:))) && !offered(#selector(WhiteboardCanvasView.redo(_:))))
        canvas.undo(nil)
        #expect(harness.board.document.items.count == 4)
        canvas.paste(nil)
        #expect(harness.board.document.items.count == 8)
    }
}
