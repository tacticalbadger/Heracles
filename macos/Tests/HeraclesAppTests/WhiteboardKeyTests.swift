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

    // MARK: What comes from outside the board

    private func picture(named name: String, in folder: URL) throws -> URL {
        let image = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            rect.fill()
            return true
        }
        let tiff = try #require(image.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: tiff))
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        let file = folder.appendingPathComponent(name)
        try png.write(to: file)
        return file
    }

    private func blocks(of id: String, in harness: BoardHarness) -> [JSONValue] {
        guard case .card(_, _, let blocks) = harness.board.document.item(id)?.kind else { return [] }
        return blocks
    }

    @Test func aNoteDroppedOnABoardBecomesALinkWhereItWasLetGo() throws {
        let harness = BoardHarness(#"{"type":"doc"}"#)
        harness.board.noteID = "this-board"
        #expect(harness.board.drop(noteID: "note-1", at: CGPoint(x: 500, y: 300)))
        let link = try #require(harness.board.document.items.first)
        guard case .link(_, let width, let noteID) = link.kind else {
            Issue.record("a note dropped is a link")
            return
        }
        #expect(noteID == "note-1" && width == 260)
        #expect(harness.frame(link.id).midX == 500 && harness.frame(link.id).midY == 300)
        #expect(harness.board.selection == [link.id])
        #expect((harness.board.view(of: link.id) as? BoardLinkView)?.title == "Trip plan")
        harness.board.undo()
        #expect(harness.board.document.items.isEmpty, "one step")

        // A board is not linked to from itself, and a board in the trash takes nothing.
        #expect(!harness.board.drop(noteID: "this-board", at: .zero))
        harness.board.isEditable = false
        #expect(!harness.board.drop(noteID: "note-1", at: .zero))
        #expect(harness.board.document.items.isEmpty)
    }

    @Test func aPictureFileDroppedBecomesACardHoldingThePicture() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-board-drop-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let map = try picture(named: "Map of the bay.png", in: folder)
        let words = folder.appendingPathComponent("notes.txt")
        try "not a picture".write(to: words, atomically: true, encoding: .utf8)

        let harness = BoardHarness(#"{"type":"doc"}"#)
        #expect(harness.board.drop(pictures: [map, words], at: CGPoint(x: 100, y: 200)))
        #expect(harness.board.document.items.count == 1)
        let card = try #require(harness.board.document.items.first)
        #expect(harness.frame(card.id).origin == CGPoint(x: 100, y: 200))
        let held = blocks(of: card.id, in: harness)
        #expect(held.count == 1)
        #expect(held.first?["type"]?.stringValue == "image")
        #expect(held.first?["attrs"]?["src"]?.stringValue == "heracles-image://local/image1", "kept by the app, not left as a file's path")
        #expect(held.first?["attrs"]?["alt"]?.stringValue == "Map of the bay")
        #expect(harness.cards.stored.count == 1)
        #expect(harness.board.selection == [card.id])
        // Nothing that is a picture: nothing is taken.
        #expect(!harness.board.drop(pictures: [words], at: .zero))
        #expect(harness.board.document.items.count == 1)
    }

    @Test func theCanvasTakesDragsOfNotesAndOfPictureFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-board-drag-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let harness = BoardHarness(#"{"type":"doc"}"#)
        let canvas = harness.board.canvas
        #expect(Set(canvas.registeredDraggedTypes) == [.sidebarNote, .fileURL])

        let clipboard = BoardHarness.clipboard()
        defer { clipboard.releaseGlobally() }
        clipboard.clearContents()
        clipboard.setString("note-1", forType: .sidebarNote)
        let note = DragStandIn(clipboard)
        note.draggingLocation = canvas.convert(CGPoint(x: 300, y: 200), to: nil)
        #expect(canvas.draggingEntered(note) == .copy)
        #expect(canvas.draggingUpdated(note) == .copy)
        #expect(canvas.performDragOperation(note))
        #expect(harness.board.document.items.count == 1)
        #expect(harness.frame(harness.board.document.items[0].id).midX == 300)

        clipboard.clearContents()
        clipboard.writeObjects([try picture(named: "Bay.png", in: folder) as NSURL])
        #expect(canvas.draggingEntered(DragStandIn(clipboard)) == .copy)
        #expect(canvas.performDragOperation(DragStandIn(clipboard)))
        #expect(harness.board.document.items.count == 2)

        // A file that is no picture, and text, are not taken.
        let words = folder.appendingPathComponent("notes.txt")
        try "words".write(to: words, atomically: true, encoding: .utf8)
        clipboard.clearContents()
        clipboard.writeObjects([words as NSURL])
        #expect(canvas.draggingEntered(DragStandIn(clipboard)) == [])
        #expect(!canvas.performDragOperation(DragStandIn(clipboard)))
        clipboard.clearContents()
        clipboard.setString("just words", forType: .string)
        #expect(canvas.draggingEntered(DragStandIn(clipboard)) == [])
        #expect(harness.board.document.items.count == 2)
    }

    @Test func aCardThatIsNotBeingTypedInLeavesDropsToTheCanvas() throws {
        let harness = BoardHarness([boardCard("card", 0, 0, text: "Friday")])
        let card = try #require(harness.card("card"))
        #expect(card.editor.page.registeredDraggedTypes.isEmpty, "or a picture dropped over it would be refused by its page and go nowhere")
        harness.board.beginEditing("card")
        #expect(card.editor.page.registeredDraggedTypes == [.fileURL], "while it is typed in, a picture dropped on it goes into it")
        harness.board.endEditingIfNeeded()
        #expect(card.editor.page.registeredDraggedTypes.isEmpty)
    }

    @Test func textPastedFromElsewhereBecomesACard() throws {
        let harness = BoardHarness(#"{"type":"doc"}"#)
        let clipboard = BoardHarness.clipboard()
        defer { clipboard.releaseGlobally() }
        clipboard.clearContents()
        clipboard.setString("Book the ferry\n\nWater the plants\n", forType: .string)
        harness.board.pasteboard = clipboard
        #expect(harness.board.canPerform(.paste))
        harness.board.perform(.paste)

        let card = try #require(harness.board.document.items.first)
        #expect(card.kind.isCard)
        #expect(harness.cardText(card.id) == "Book the ferry\nWater the plants", "a paragraph for each line that has words")
        #expect(harness.board.selection == [card.id])
        let frame = harness.frame(card.id)
        #expect(frame.width == 320)
        #expect(abs(frame.midX - harness.visible.midX) < 1, "in the middle of what is in view")
        #expect(harness.card(card.id)?.editor.document.blocks.map(\.text.string) == ["Book the ferry", "Water the plants"])
        harness.board.undo()
        #expect(harness.board.document.items.isEmpty)
    }

    @Test func richTextPastedIsConvertedByTheCore() throws {
        let harness = BoardHarness(#"{"type":"doc"}"#)
        harness.cards.converted = #"{"type":"doc","content":[{"type":"heading","attrs":{"level":2},"content":[{"type":"text","text":"Converted"}]}]}"#
        let clipboard = BoardHarness.clipboard()
        defer { clipboard.releaseGlobally() }
        clipboard.clearContents()
        clipboard.setString("<h2 onclick=\"x()\">Raw</h2>", forType: .html)
        clipboard.setString("Raw", forType: .string)
        harness.board.pasteboard = clipboard
        harness.board.perform(.paste)
        #expect(harness.cards.html == ["<h2 onclick=\"x()\">Raw</h2>"], "the app converts it, by the rules it has for a page")
        let card = try #require(harness.board.document.items.first)
        #expect(harness.cardText(card.id) == "Converted")
        #expect(blocks(of: card.id, in: harness).first?["type"]?.stringValue == "heading")
    }

    @Test func aPicturePastedBecomesACardHoldingIt() throws {
        let harness = BoardHarness(#"{"type":"doc"}"#)
        let clipboard = BoardHarness.clipboard()
        defer { clipboard.releaseGlobally() }
        clipboard.clearContents()
        clipboard.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png)
        harness.board.pasteboard = clipboard
        #expect(harness.board.canPerform(.paste), "a screenshot on the clipboard is something a board takes")
        harness.board.perform(.paste)
        let card = try #require(harness.board.document.items.first)
        #expect(blocks(of: card.id, in: harness).first?["type"]?.stringValue == "image")
        #expect(harness.cards.stored.count == 1)
    }

    @Test func pasteIsOfferedForWhatABoardTakes() {
        let harness = BoardHarness(#"{"type":"doc"}"#)
        let clipboard = BoardHarness.clipboard()
        defer { clipboard.releaseGlobally() }
        harness.board.pasteboard = clipboard
        let paste = NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        clipboard.clearContents()
        #expect(!harness.board.canvas.validateUserInterfaceItem(paste))
        for fill: (NSPasteboard) -> Void in [
            { $0.setString("words", forType: .string) },
            { $0.setString("<p>words</p>", forType: .html) },
            { $0.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png) },
            { $0.setString(#"{"type":"doc","content":[{"type":"boardShape","attrs":{"id":"s","x":0,"y":0,"width":50,"height":50,"shape":"rectangle","color":"blue"}}]}"#, forType: WhiteboardController.pasteboardType) },
        ] {
            clipboard.clearContents()
            fill(clipboard)
            #expect(harness.board.canvas.validateUserInterfaceItem(paste), "\(clipboard.types ?? [])")
        }
        clipboard.clearContents()
        clipboard.setData(Data([1, 2, 3]), forType: NSPasteboard.PasteboardType("com.example.unknown"))
        #expect(!harness.board.canvas.validateUserInterfaceItem(paste))
        // Words that are only spaces make no card.
        clipboard.clearContents()
        clipboard.setString("  \n ", forType: .string)
        harness.board.perform(.paste)
        #expect(harness.board.document.items.isEmpty)
    }
}
