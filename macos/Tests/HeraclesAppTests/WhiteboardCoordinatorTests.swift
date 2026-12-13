import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// A whiteboard in a pane, against a real core in a throwaway folder:
/// loading it, saving it, and what happens when another window saves it.
@MainActor
struct WhiteboardCoordinatorTests {
    let directory: URL
    let store: Store
    let model: AppModel
    let coordinator: WhiteboardCoordinator
    let window: NSWindow
    let note: Note

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-board-tests-\(UUID().uuidString)")
        store = try Store(dataDir: directory.appendingPathComponent("library").path)
        model = try AppModel(store: store)
        let notebook = model.library.notebooks[0].note
        note = try #require(model.createNote(.whiteboard, in: notebook.id, title: "Trip board"))
        coordinator = WhiteboardCoordinator(model: model)
        coordinator.board.pasteboard = BoardHarness.clipboard()
        _ = NSApplication.shared
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = coordinator.board.scrollView
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        window.layoutIfNeeded()
    }

    private var board: WhiteboardController { coordinator.board }

    private func revision(_ id: String? = nil) throws -> Int64 {
        try #require(try store.getDocument(noteId: id ?? note.id)).revision
    }

    private func stored(_ id: String? = nil) throws -> BoardDocument {
        let document = try #require(try store.getDocument(noteId: id ?? note.id))
        return try #require(BoardDocument(json: document.content))
    }

    private func wait(_ seconds: Double = 60, until done: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !done(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        return done()
    }

    private func show(_ shown: Note? = nil, editable: Bool = true) {
        let shown = shown ?? note
        coordinator.show(noteID: shown.id, editable: editable, change: model.documentChange(for: shown.id))
    }

    /// Save a board from somewhere else: another window.
    private func saveElsewhere(_ items: [BoardItem]) throws {
        _ = try store.saveDocument(noteId: note.id, content: BoardDocument(items: items).json, origin: "another-window")
    }

    @Test func aBoardIsShownFromTheLibraryAndOpeningItSavesNothing() async throws {
        try saveElsewhere([boardCard("c", 0, 0, text: "Book the ferry"), boardShape("s", CGRect(x: 400, y: 0, width: 100, height: 100))])
        let before = try revision()
        show()
        #expect(board.document.items.map(\.id) == ["c", "s"])
        #expect(coordinator.shownNoteID == note.id)
        #expect(board.isEditable)
        try? await Task.sleep(for: .milliseconds(500))
        #expect(try revision() == before, "looking at a board changes nothing")
        #expect(!board.canUndo)
    }

    @Test func aChangeIsSavedAThirdOfASecondLaterWithTheCoordinatorsNameOnIt() async throws {
        show()
        let before = try revision()
        board.change { $0.add(boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100))) }
        #expect(try revision() == before, "not at once")
        #expect(await wait { (try? revision()) == before + 1 })
        #expect(try stored().items.map(\.id) == ["s"])
        #expect(model.documentChange(for: note.id) == DocumentChange(revision: before + 1, origin: coordinator.coordinatorID))
        // Several changes close together are one save.
        board.change { $0.move(["s"], by: CGSize(width: 10, height: 0)) }
        board.change { $0.move(["s"], by: CGSize(width: 10, height: 0)) }
        #expect(await wait { (try? revision()) == before + 2 })
        try? await Task.sleep(for: .milliseconds(500))
        #expect(try revision() == before + 2)
    }

    @Test func whatIsTypedInACardIsSavedAndFoundBySearch() async throws {
        try saveElsewhere([boardCard("c", 0, 0, text: "Book the ferry")])
        show()
        board.beginEditing("c")
        let typing = try #require(window.firstResponder as? BlockTextView)
        typing.insertText(" zzboardword", replacementRange: typing.selectedRange())
        #expect(await wait { (try? store.searchNotes(query: "zzboardword", limit: 5).map(\.note.id)) == [note.id] })
        #expect(board.editingCard == "c", "saving does not take the caret out of the card")
        #expect(window.firstResponder === typing)
    }

    @Test func anotherWindowsSaveIsReadInAndTheHistoryIsDropped() async throws {
        show()
        board.change { $0.add(boardShape("mine", CGRect(x: 0, y: 0, width: 100, height: 100))) }
        coordinator.save()
        #expect(board.canUndo)
        try saveElsewhere([boardShape("theirs", CGRect(x: 0, y: 0, width: 50, height: 50))])
        show()
        #expect(board.document.items.map(\.id) == ["theirs"])
        #expect(!board.canUndo, "a step kept from before would write over the other's work")
    }

    @Test func aSaveFromElsewhereDoesNotReplaceWhatIsBeingChangedHere() async throws {
        show()
        board.change { $0.add(boardShape("mine", CGRect(x: 0, y: 0, width: 100, height: 100))) }
        // Before this one has saved, another window does.
        try saveElsewhere([boardShape("theirs", CGRect(x: 0, y: 0, width: 50, height: 50))])
        show()
        #expect(board.document.items.map(\.id) == ["mine"], "what is being changed here is not dropped")
        coordinator.save()
        #expect(try stored().items.map(\.id) == ["mine"], "and the other then follows this one")
    }

    @Test func theCardBeingTypedInKeepsItsCaretWhenSomethingElseChanged() async throws {
        let card = boardCard("c", 0, 0, text: "Book the ferry")
        try saveElsewhere([card])
        show()
        board.beginEditing("c")
        let typing = try #require(window.firstResponder as? BlockTextView)
        typing.setSelectedRange(NSRange(location: 4, length: 0))
        // Another window adds a shape, and leaves the card as it is.
        try saveElsewhere([card, boardShape("theirs", CGRect(x: 400, y: 0, width: 50, height: 50))])
        show()
        #expect(board.document.items.map(\.id) == ["c", "theirs"])
        #expect(board.editingCard == "c")
        #expect(window.firstResponder === typing, "the same text view still has the keyboard")
        #expect(typing.selectedRange() == NSRange(location: 4, length: 0))
        // Where the reader was looking is not moved either.
        #expect(board.view(of: "theirs") != nil)
    }

    @Test func leavingTheBoardSavesWhatWasNotSaved() async throws {
        let other = try #require(model.createNote(.whiteboard, in: note.parentId, title: "Other"))
        show()
        let before = try revision()
        board.change { $0.add(boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100))) }
        show(other)
        #expect(coordinator.shownNoteID == other.id)
        #expect(board.document.items.isEmpty)
        #expect(await wait { (try? revision()) == before + 1 })
        #expect(try stored().items.map(\.id) == ["s"], "the first board was saved, not the second written over it")
        #expect(try stored(other.id).items.isEmpty)

        // And when its pane closes.
        board.change { $0.add(boardShape("t", CGRect(x: 0, y: 0, width: 100, height: 100))) }
        coordinator.saveAfterUpdate()
        await coordinator.flush()
        #expect(try stored(other.id).items.map(\.id) == ["t"])
    }

    @Test func aBoardInTheTrashIsShownAndCannotBeChanged() throws {
        try saveElsewhere([boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100))])
        show(editable: false)
        #expect(board.document.items.count == 1)
        #expect(!board.isEditable)
        board.change { $0.remove(["s"], BoardLayout()) }
        #expect(board.document.items.count == 1)
        // Put back, it can be changed again without being loaded again.
        show(editable: true)
        #expect(board.isEditable)
    }

    @Test func itsOwnSaveIsNotReadBackIn() async throws {
        show()
        board.change { $0.add(boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100))) }
        coordinator.save()
        #expect(board.canUndo)
        show()
        #expect(board.canUndo, "its own save is not another's: the steps to undo are kept")
        #expect(board.document.items.map(\.id) == ["s"])
    }

    @Test func aLinkShowsItsNotesNameAndFollowsARename() throws {
        let page = try #require(model.createNote(.page, in: note.parentId, title: "Trip plan"))
        model.setIcon(page.id, to: "🧭")
        try saveElsewhere([boardLink("link", 0, 0, to: page.id), boardLink("gone", 0, 100, to: "no such note")])
        show()
        let link = try #require(board.view(of: "link") as? BoardLinkView)
        #expect(link.title == "Trip plan")
        #expect(link.icon == "🧭")
        #expect((board.view(of: "gone") as? BoardLinkView)?.title == "Missing note")
        model.rename(page.id, to: "Trip plan, final")
        coordinator.libraryChanged()
        #expect(link.title == "Trip plan, final")
        // A double-click asks the window to open it.
        var opened: [(String, Bool)] = []
        coordinator.onOpen = { opened.append(($0, $1)) }
        board.pointerDown(at: CGPoint(x: 20, y: 20), modifiers: [], clicks: 2)
        #expect(opened.map(\.0) == [page.id] && opened.map(\.1) == [false])
    }

    @Test func aPicturePastedInACardIsKeptInTheImageStore() throws {
        try saveElsewhere([boardCard("c", 0, 0, text: "Map")])
        show()
        board.beginEditing("c")
        let card = try #require(board.view(of: "c") as? WhiteboardCardView)
        let clipboard = NSPasteboard(name: NSPasteboard.Name("heracles-board-test-\(UUID().uuidString)"))
        defer { clipboard.releaseGlobally() }
        clipboard.clearContents()
        let picture = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            rect.fill()
            return true
        }
        let png = try #require(picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
        clipboard.setData(png, forType: .png)
        #expect(card.editor.paste(from: clipboard))
        coordinator.save()
        let content = try #require(try store.getDocument(noteId: note.id)).content
        #expect(content.contains("heracles-image://local/"), "the card's picture is in the image store: \(content.prefix(300))")
        #expect(try store.collectUnusedImages(minAgeSeconds: 0).isEmpty)
    }

    @Test func theAppWaitsForABoardWhenItQuits() async throws {
        show()
        let before = try revision()
        board.change { $0.add(boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100))) }
        await model.flushEditors()
        #expect(try revision() == before + 1)
        #expect(try stored().items.map(\.id) == ["s"])
    }

    @Test func whereTheReaderWasIsKeptForEachBoardAndPutBack() throws {
        let other = try #require(model.createNote(.whiteboard, in: note.parentId, title: "Other"))
        var places: [String: BoardPlace] = [:]
        coordinator.placeFor = { places[$0] }
        coordinator.keepPlace = { places[$0] = $1 }
        try saveElsewhere([boardCard("c", 2_000, 2_000, text: "Far")])
        show()
        board.zoom(to: 2, around: nil)
        board.center(on: CGPoint(x: 100, y: 100))
        let place = BoardPlace(origin: board.visibleBoard.origin, zoom: 2)
        show(other)
        #expect(places[note.id] == place, "kept when the pane goes to another board")
        show()
        #expect(board.zoom == 2)
        #expect(abs(board.visibleBoard.minX - place.origin.x) < 1 && abs(board.visibleBoard.minY - place.origin.y) < 1)
    }

    // MARK: Found by a second reader

    private func pane(_ other: WhiteboardCoordinator) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = other.board.scrollView
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        window.layoutIfNeeded()
        return window
    }

    private func text(of id: String, in document: BoardDocument) -> String {
        guard case .card(_, _, let blocks) = document.item(id)?.kind else { return "" }
        return BoardDocument.plainText(of: blocks)
    }

    @Test func twoViewsOfABoardChangedCloseTogetherKeepWhatBothDid() async throws {
        try saveElsewhere([boardCard("c", 0, 0, text: "Book the ferry"), boardShape("s", CGRect(x: 400, y: 0, width: 100, height: 100))])
        show()
        // The same board in two panes of one window, as Split Right puts it.
        let other = WhiteboardCoordinator(model: model)
        let both = NSView(frame: NSRect(x: 0, y: 0, width: 1800, height: 700))
        window.contentView = both
        board.scrollView.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        other.board.scrollView.frame = NSRect(x: 900, y: 0, width: 900, height: 700)
        both.addSubview(board.scrollView)
        both.addSubview(other.board.scrollView)
        window.layoutIfNeeded()
        other.show(noteID: note.id, editable: true, change: model.documentChange(for: note.id))
        // Typed in a card here, and not yet saved.
        board.beginEditing("c")
        let typing = try #require(window.firstResponder as? BlockTextView)
        typing.insertText(" at nine", replacementRange: typing.selectedRange())
        #expect(try text(of: "c", in: stored()) == "Book the ferry")
        // At once the other pane is clicked in, which gives it the
        // keyboard. Before anything is done there, this one hands over
        // what it holds and the other reads it.
        #expect(window.makeFirstResponder(other.board.canvas))
        #expect(try text(of: "c", in: stored()) == "Book the ferry at nine", "saved the moment the other took the keyboard")
        #expect(text(of: "c", in: other.board.document) == "Book the ferry at nine", "and read there before anything is done")
        // Something is moved there, and saved.
        other.board.change { $0.move(["s"], by: CGSize(width: 0, height: 300)) }
        other.save()
        show()
        let kept = try stored()
        #expect(text(of: "c", in: kept) == "Book the ferry at nine", "what was typed is still there")
        #expect(kept.frame(of: "s", BoardLayout())?.minY == 300, "with what was moved")
        #expect(text(of: "c", in: board.document) == "Book the ferry at nine")
        #expect(board.document.frame(of: "s", board.layout)?.minY == 300)
    }

    @Test func aBoardWhoseWindowComesToTheFrontReadsWhatAnotherWindowHolds() async throws {
        try saveElsewhere([boardCard("c", 0, 0, text: "Book the ferry"), boardShape("s", CGRect(x: 400, y: 0, width: 100, height: 100))])
        show()
        let other = WhiteboardCoordinator(model: model)
        let otherWindow = pane(other)
        other.show(noteID: note.id, editable: true, change: model.documentChange(for: note.id))
        board.beginEditing("c")
        let typing = try #require(window.firstResponder as? BlockTextView)
        typing.insertText(" at nine", replacementRange: typing.selectedRange())
        // The other window is clicked in. Its canvas may have had that
        // window's keyboard all along: what it hears is that the window is
        // now the one in front, which a test says for it.
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: otherWindow)
        #expect(try text(of: "c", in: stored()) == "Book the ferry at nine")
        #expect(text(of: "c", in: other.board.document) == "Book the ferry at nine")
        // A window that is nothing to do with it says nothing to it.
        typing.insertText("!", replacementRange: typing.selectedRange())
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: NSWindow())
        #expect(try text(of: "c", in: stored()) == "Book the ferry at nine")
    }

    @Test func aSaveThatIsWaitingIsMadeThoughItsViewHasGone() async throws {
        try saveElsewhere([boardShape("t", CGRect(x: 0, y: 0, width: 100, height: 100))])
        do {
            let lone = WhiteboardCoordinator(model: model)
            let itsWindow = pane(lone)
            lone.show(noteID: note.id, editable: true, change: model.documentChange(for: note.id))
            lone.board.change { $0.move(["t"], by: CGSize(width: 0, height: 777)) }
            // Its window is closed at once, and nothing holds the view any longer.
            itsWindow.contentView = NSView()
            itsWindow.close()
        }
        // A long wait: every test of a view shares the one main thread.
        let saved = await wait(120) { (try? self.stored().frame(of: "t", BoardLayout())?.minY) == 777 }
        #expect(saved, "the change made a moment before the window closed is in the library")
    }
}
