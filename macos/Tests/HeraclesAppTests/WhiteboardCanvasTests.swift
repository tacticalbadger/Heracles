import AppKit
import Foundation
import Testing

@testable import HeraclesApp

/// A whiteboard's canvas in a window nobody sees, 900 by 700, with the test
/// standing in for the app around it.
@MainActor
final class BoardHarness: WhiteboardHost {
    let board: WhiteboardController
    let window: NSWindow
    var changes = 0
    var focuses = 0
    var opened: [String] = []
    var openedBeside: [Bool] = []
    var titles: [String: String] = ["note-1": "Trip plan"]
    var editorHost: BlockEditorHost? { cards }
    let cards = TestHost()

    init(_ json: String? = nil, width: CGFloat = 900, height: CGFloat = 700) {
        _ = NSApplication.shared
        var made = 0
        board = WhiteboardController(ids: {
            made += 1
            return "n\(made)"
        })
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = board.scrollView
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        window.layoutIfNeeded()
        board.host = self
        // Never the system's clipboard, whatever a test goes on to ask.
        board.pasteboard = Self.clipboard()
        if let json { board.load(json: json) }
    }

    convenience init(_ items: [BoardItem]) {
        self.init(BoardDocument(items: items).json)
    }

    func whiteboardDidChange(_ board: WhiteboardController) { changes += 1 }
    func whiteboardDidFocus(_ board: WhiteboardController) { focuses += 1 }

    func whiteboard(_ board: WhiteboardController, titleAndIconOf noteID: String) -> (title: String, icon: String?, symbol: String)? {
        titles[noteID].map { ($0, nil, "doc.text") }
    }

    func whiteboard(_ board: WhiteboardController, open noteID: String, beside: Bool) {
        opened.append(noteID)
        openedBeside.append(beside)
    }

    /// The views of the things on the board, back to front: every subview
    /// of the canvas but the one on top, which shows the selection.
    var thingViews: [NSView] { Array(board.canvas.subviews.dropLast()) }

    /// What can be seen of the board, in the board's own coordinates.
    var visible: CGRect { board.canvas.visibleRect }

    func frame(_ id: String) -> CGRect { board.document.frame(of: id, board.layout) ?? .null }
}

/// A card holding one paragraph.
func boardCard(_ id: String, _ x: CGFloat, _ y: CGFloat, text: String, width: CGFloat = 320, color: BoardColor? = nil) -> BoardItem {
    let block = JSONValue(text: #"{"type":"paragraph","attrs":{"blockId":"\#(id)-p"},"content":[{"type":"text","text":"\#(text)"}]}"#)!
    return BoardItem(id: id, kind: .card(frame: CGRect(x: x, y: y, width: width, height: 0), color: color, blocks: [block]))
}

@MainActor
struct WhiteboardCanvasTests {
    @Test func everyThingHasAViewInTheOrderOfTheDocument() throws {
        let harness = BoardHarness(boardExample)
        #expect(harness.board.document.items.map(\.id) == ["s1", "c1", "c2", "l1", "a1", "i1"])
        let views = harness.thingViews
        #expect(views.count == 6)
        for (view, id) in zip(views, ["s1", "c1", "c2", "l1", "a1", "i1"]) {
            #expect(view === harness.board.view(of: id), "\(id)")
        }
        // A card's view holds a real editor's page, showing its blocks.
        let card = try #require(harness.board.view(of: "c1") as? WhiteboardCardView)
        #expect(card.editor.setting == .card)
        #expect(card.editor.page.superview === card)
        #expect(card.editor.document.blocks.map(\.text.string) == ["Friday", "Book the ferry"])
        #expect(card.editor.page.textView(for: "p1") != nil)
        #expect(!card.editor.isEditable, "nobody is typing in it yet")
    }

    @Test func aCardsViewIsWhereTheDocumentSaysAndAsTallAsItsText() throws {
        let harness = BoardHarness(boardExample)
        let card = try #require(harness.board.view(of: "c1") as? WhiteboardCardView)
        #expect(card.frame.origin == CGPoint(x: 80, y: 90))
        #expect(card.frame.width == 320)
        #expect(card.frame.height == card.editor.page.frame.height, "as tall as the page of its editor")
        #expect(card.frame.height > 50, "a heading and a line")
        #expect(harness.board.layout.cardHeights["c1"] == card.frame.height - 24)
        #expect(harness.frame("c1") == card.frame)
        // The sticky was made 200 tall and its text is shorter: it keeps its least height.
        #expect(harness.board.view(of: "c2")?.frame == CGRect(x: 430, y: 90, width: 200, height: 200))
        #expect(harness.board.view(of: "s1")?.frame == CGRect(x: 40, y: 40, width: 520, height: 300))
        #expect(harness.board.view(of: "l1")?.frame == CGRect(x: 80, y: 420, width: 260, height: 40))
    }

    @Test func aStrokeLiesOverACardWhenItIsInFrontOfIt() throws {
        let harness = BoardHarness([
            boardCard("card", 0, 0, text: "Under"),
            boardInk("ink", [CGPoint(x: -20, y: 20), CGPoint(x: 400, y: 30)]),
            boardShape("shape", CGRect(x: 100, y: -20, width: 100, height: 100)),
        ])
        let views = harness.thingViews
        let card = try #require(views.firstIndex { $0 === harness.board.view(of: "card") })
        let ink = try #require(views.firstIndex { $0 === harness.board.view(of: "ink") })
        let shape = try #require(views.firstIndex { $0 === harness.board.view(of: "shape") })
        #expect(card < ink && ink < shape, "later in the list is drawn in front")
        #expect(views[ink].frame.intersects(views[card].frame))
        // Bring the card to the front and it is drawn last.
        harness.board.change { $0.bringToFront(["card"]) }
        #expect(harness.thingViews.last === harness.board.view(of: "card"))
    }

    @Test func anArrowsViewCoversBothItsEndsAndFollowsAMove() throws {
        let harness = BoardHarness([
            boardShape("a", CGRect(x: 0, y: 0, width: 100, height: 100)),
            boardShape("b", CGRect(x: 300, y: 0, width: 100, height: 100)),
            boardArrow("ab", .item("a"), .item("b")),
        ])
        let arrow = try #require(harness.board.view(of: "ab"))
        #expect(arrow.frame.contains(CGPoint(x: 100, y: 50)) && arrow.frame.contains(CGPoint(x: 300, y: 50)))
        harness.board.change { $0.move(["b"], by: CGSize(width: 0, height: 400)) }
        let ends = try #require(harness.board.document.ends(ofArrow: "ab", harness.board.layout))
        #expect(ends.to.y >= 400, "on the edge of the shape where it now is")
        #expect(arrow.frame.contains(ends.from) && arrow.frame.contains(ends.to), "its view went with it")
        #expect(harness.board.view(of: "ab") === arrow)
    }

    @Test func viewsAreKeptWhenTheDocumentChangesAroundThem() throws {
        let harness = BoardHarness(boardExample)
        let card = try #require(harness.board.view(of: "c1") as? WhiteboardCardView)
        let editor = card.editor
        harness.board.change { $0.add(boardShape("new", CGRect(x: 0, y: 0, width: 50, height: 50))) }
        #expect(harness.board.view(of: "c1") === card)
        #expect((harness.board.view(of: "c1") as? WhiteboardCardView)?.editor === editor, "the editor being typed in is never thrown away")
        #expect(harness.thingViews.count == 7)
        harness.board.change { $0.remove(["new", "s1"], harness.board.layout) }
        #expect(harness.thingViews.count == 5)
        #expect(harness.board.view(of: "s1") == nil)
    }

    @Test func whatCanBeScrolledToIsEverythingAndAScreenRound() {
        let harness = BoardHarness([boardCard("far", 5_000, 5_000, text: "Far"), boardCard("back", -3_000, -2_000, text: "Back")])
        let reach = harness.board.canvas.bounds
        let all = harness.frame("far").union(harness.frame("back"))
        #expect(reach.contains(all.insetBy(dx: -900, dy: -700)), "\(reach)")
        // Each is where the document says, in the canvas's own coordinates.
        #expect(harness.board.view(of: "back")?.frame.origin == CGPoint(x: -3_000, y: -2_000))
        #expect(harness.board.canvas.frame.size == reach.size)
    }

    @Test func theCanvasAnswersForEveryThingOnIt() throws {
        let harness = BoardHarness(boardExample)
        let canvas = harness.board.canvas
        let superview = try #require(canvas.superview)
        for point in [CGPoint(x: 100, y: 110), CGPoint(x: 700, y: 600), CGPoint(x: 50, y: 50)] {
            #expect(canvas.hitTest(superview.convert(point, from: canvas)) === canvas, "\(point)")
        }
    }

    @Test func zoomStepsStopAtTheEndsAndFitShowsEverything() {
        let harness = BoardHarness([boardCard("a", 0, 0, text: "A"), boardCard("b", 3_000, 1_500, text: "B")])
        harness.board.actualSize()
        #expect(harness.board.zoom == 1)
        harness.board.zoomIn()
        #expect(harness.board.zoom == 1.25)
        #expect(harness.board.scrollView.magnification == 1.25)
        for _ in 0..<40 { harness.board.zoomIn() }
        #expect(harness.board.zoom == 4)
        for _ in 0..<40 { harness.board.zoomOut() }
        #expect(harness.board.zoom == 0.1)

        harness.board.zoomToFit()
        #expect(harness.board.zoom < 1)
        #expect(harness.visible.contains(harness.frame("a")) && harness.visible.contains(harness.frame("b")), "\(harness.visible)")
    }

    @Test func aNewBoardOpensWithItsOriginInTheMiddle() {
        let harness = BoardHarness(#"{"type":"doc"}"#)
        #expect(harness.board.zoom == 1)
        #expect(abs(harness.visible.midX) < 1 && abs(harness.visible.midY) < 1, "\(harness.visible)")
    }

    /// As the app does it: the board is given its document before its view
    /// is in a window, or has a size.
    private func loadedBeforeItIsShown(_ json: String) -> (WhiteboardController, NSWindow) {
        _ = NSApplication.shared
        let board = WhiteboardController()
        board.load(json: json)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // Inside another view, as a pane has it. It is given its size
        // first and put in the window after: nothing tells it of a new
        // size once it is there.
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        board.scrollView.frame = holder.bounds
        holder.addSubview(board.scrollView)
        window.contentView = holder
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        window.layoutIfNeeded()
        return (board, window)
    }

    @Test func aBoardLoadedBeforeItsPaneHasAWindowIsPlacedWhenItHasOne() async {
        let (empty, emptyWindow) = loadedBeforeItIsShown(#"{"type":"doc"}"#)
        // Placing waits for the pane to have its size.
        try? await Task.sleep(for: .milliseconds(50))
        #expect(emptyWindow.contentView != nil)
        #expect(abs(empty.visibleBoard.midX) < 2 && abs(empty.visibleBoard.midY) < 2, "a new board's origin is in the middle: \(empty.visibleBoard)")
        #expect(empty.zoom == 1)

        let wide = BoardDocument(items: [boardCard("a", 0, 0, text: "A"), boardCard("b", 3_000, 0, text: "B")])
        let (old, oldWindow) = loadedBeforeItIsShown(wide.json)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(oldWindow.contentView != nil)
        #expect(old.zoom < 1, "an old board is fitted to the pane")
        let frames = ["a", "b"].compactMap { old.document.frame(of: $0, old.layout) }
        #expect(frames.count == 2 && frames.allSatisfy { old.visibleBoard.contains($0) }, "\(old.visibleBoard)")
    }

    @Test func aPaneResizedLaterDoesNotMoveTheReader() async {
        let (board, window) = loadedBeforeItIsShown(#"{"type":"doc"}"#)
        try? await Task.sleep(for: .milliseconds(50))
        board.center(on: CGPoint(x: 500, y: 400))
        let before = board.visibleBoard.origin
        // The window is made bigger, and the pane with it.
        board.scrollView.autoresizingMask = [.width, .height]
        window.setContentSize(NSSize(width: 1_100, height: 800))
        window.layoutIfNeeded()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(board.scrollView.frame.width == 1_100)
        #expect(board.visibleBoard.origin == before, "placing happens once: \(board.visibleBoard) was at \(before)")
        #expect(board.visibleBoard.width > 1_000, "and more of the board is in view")
    }

    @Test func anOldBoardOpensFittedAndNoCloserThanItsTrueSize() {
        let wide = BoardHarness([boardCard("a", 0, 0, text: "A"), boardCard("b", 3_000, 0, text: "B")])
        #expect(wide.board.zoom < 1)
        #expect(wide.visible.contains(wide.frame("a")) && wide.visible.contains(wide.frame("b")))

        let small = BoardHarness([boardCard("a", 5_000, 5_000, text: "A")])
        #expect(small.board.zoom == 1, "one small card is not blown up to fill the pane")
        #expect(small.visible.contains(small.frame("a")), "but it is brought into view")
    }

    @Test func aPinchIsFollowed() {
        let harness = BoardHarness(boardExample)
        harness.board.scrollView.magnification = 2.5
        NotificationCenter.default.post(name: NSScrollView.didEndLiveMagnifyNotification, object: harness.board.scrollView)
        #expect(harness.board.zoom == 2.5)
        #expect(harness.board.scrollView.minMagnification == 0.1 && harness.board.scrollView.maxMagnification == 4)
        #expect(harness.board.scrollView.allowsMagnification)
    }

    @Test func aBoardThatIsNotABoardIsNotLoadedAndTheOldOneStays() {
        let harness = BoardHarness(boardExample)
        #expect(!harness.board.load(json: "nonsense"))
        #expect(harness.board.document.items.count == 6)
        #expect(harness.thingViews.count == 6)
    }

    @Test func aChangeIsOneStepAndTheHostIsToldOnce() {
        let harness = BoardHarness(boardExample)
        #expect(!harness.board.canUndo)
        #expect(harness.changes == 0, "opening a board changes nothing")
        let before = harness.board.document
        harness.board.change { board in
            board.move(["s1"], by: CGSize(width: 10, height: 0))
            board.setColor(.pink, of: ["s1"])
        }
        #expect(harness.changes == 1)
        #expect(harness.board.canUndo)
        #expect(harness.board.view(of: "s1")?.frame.minX == 50)

        harness.board.undo()
        #expect(harness.board.document == before)
        #expect(harness.board.view(of: "s1")?.frame.minX == 40)
        #expect(harness.changes == 2)
        #expect(!harness.board.canUndo && harness.board.canRedo)
        harness.board.redo()
        #expect(harness.board.view(of: "s1")?.frame.minX == 50)

        // A change that changes nothing is no step.
        let steps = harness.changes
        harness.board.change { $0.move(["nobody"], by: CGSize(width: 5, height: 5)) }
        #expect(harness.changes == steps)
        // Loading a board forgets the steps of the one before.
        harness.board.load(json: boardExample)
        #expect(!harness.board.canUndo && !harness.board.canRedo)
    }

    @Test func selectingTakesWholeGroupsAndOnlyWhatIsThere() {
        let harness = BoardHarness(boardExample)
        harness.board.change { $0.group(["c1", "s1"], as: "g") }
        harness.board.select(["c1", "nobody"])
        #expect(harness.board.selection == ["c1", "s1"])
        harness.board.change { $0.remove(["s1"], harness.board.layout) }
        #expect(harness.board.selection == ["c1"], "what is gone is no longer selected")
        harness.board.select([])
        #expect(harness.board.selection.isEmpty)
    }

    @Test func theJSONHasWhatIsBeingTypedInACard() throws {
        let harness = BoardHarness(boardExample)
        let card = try #require(harness.board.view(of: "c1") as? WhiteboardCardView)
        card.editor.isEditable = true
        card.editor.select(.caret("p1", 14))
        card.editor.insertText(" at nine")
        #expect(harness.board.json.contains("Book the ferry at nine"))
        #expect(harness.changes == 1, "and whoever saves it was told")
        let read = try #require(BoardDocument(json: harness.board.json))
        #expect(read == harness.board.document)
    }

    @Test func aCardGrowsWithItsTextAndWhatIsJoinedToItFollows() throws {
        let harness = BoardHarness([
            boardCard("c", 0, 0, text: "One"),
            boardArrow("a", .item("c"), .point(CGPoint(x: 160, y: 900))),
        ])
        let card = try #require(harness.board.view(of: "c") as? WhiteboardCardView)
        let before = card.frame.height
        let end = try #require(harness.board.document.ends(ofArrow: "a", harness.board.layout)).from
        card.editor.isEditable = true
        card.editor.select(.caret("c-p", 3))
        for _ in 0..<4 { (harness.window.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.insertNewline(_:))) }
        #expect(card.frame.height > before + 60)
        let after = try #require(harness.board.document.ends(ofArrow: "a", harness.board.layout)).from
        #expect(after.y > end.y + 60, "the arrow leaves from the card's new bottom edge")
        #expect(harness.board.view(of: "a")?.frame.contains(after) == true)
    }

    @Test func aBoardThatCannotBeChangedTakesNoChange() {
        let harness = BoardHarness(boardExample)
        harness.board.isEditable = false
        harness.board.change { $0.move(["s1"], by: CGSize(width: 10, height: 0)) }
        #expect(harness.board.view(of: "s1")?.frame.minX == 40)
        #expect(harness.changes == 0)
        #expect(!harness.board.canUndo)
    }

    @Test func aLinkShowsItsNotesNameAndSaysWhenItIsMissing() throws {
        let harness = BoardHarness([boardLink("here", 0, 0, to: "note-1"), boardLink("gone", 0, 100, to: "deleted")])
        let here = try #require(harness.board.view(of: "here") as? BoardLinkView)
        let gone = try #require(harness.board.view(of: "gone") as? BoardLinkView)
        #expect(here.title == "Trip plan")
        #expect(gone.title == "Missing note")
        #expect(gone.isMissing && !here.isMissing)
        harness.titles["note-1"] = "Trip plan, final"
        harness.board.refreshLinks()
        #expect(here.title == "Trip plan, final")
    }
}
