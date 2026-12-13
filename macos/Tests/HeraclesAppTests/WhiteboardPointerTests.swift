import AppKit
import Foundation
import Testing

@testable import HeraclesApp

extension BoardHarness {
    /// A click: down and up at one place.
    func click(_ point: CGPoint, _ modifiers: NSEvent.ModifierFlags = [], clicks: Int = 1) {
        board.pointerDown(at: point, modifiers: modifiers, clicks: clicks)
        board.pointerUp(at: point, modifiers: modifiers)
    }

    /// A drag: down at one place, through the places between, and up at another.
    func drag(from start: CGPoint, to end: CGPoint, _ modifiers: NSEvent.ModifierFlags = [], steps: Int = 4, letGo: Bool = true) {
        board.pointerDown(at: start, modifiers: modifiers, clicks: 1)
        for step in 1...steps {
            let part = CGFloat(step) / CGFloat(steps)
            board.pointerDragged(to: CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part), modifiers: modifiers)
        }
        if letGo { board.pointerUp(at: end, modifiers: modifiers) }
    }

    func middle(_ id: String) -> CGPoint {
        let frame = frame(id)
        return CGPoint(x: frame.midX, y: frame.midY)
    }
}

@MainActor
struct WhiteboardPointerTests {
    /// Two shapes apart, a card, and a shape behind the card.
    private func board() -> BoardHarness {
        BoardHarness([
            boardShape("under", CGRect(x: 380, y: 280, width: 300, height: 200)),
            boardShape("a", CGRect(x: 0, y: 0, width: 100, height: 100)),
            boardShape("b", CGRect(x: 200, y: 0, width: 100, height: 100)),
            boardCard("card", 400, 300, text: "Friday", width: 200),
        ])
    }

    @Test func aClickSelectsShiftAddsAndTakesAwayAndEmptyCanvasSelectsNothing() {
        let harness = board()
        harness.click(harness.middle("a"))
        #expect(harness.board.selection == ["a"])
        harness.click(harness.middle("b"))
        #expect(harness.board.selection == ["b"], "a click on another selects that one alone")
        harness.click(harness.middle("a"), .shift)
        #expect(harness.board.selection == ["a", "b"])
        harness.click(harness.middle("a"), .shift)
        #expect(harness.board.selection == ["b"])
        harness.click(CGPoint(x: 150, y: 600))
        #expect(harness.board.selection.isEmpty)
        #expect(!harness.board.canUndo, "selecting is not a step")
        #expect(harness.changes == 0)
    }

    @Test func aClickOnOneOfAGroupSelectsTheGroup() {
        let harness = board()
        harness.board.change { $0.group(["a", "b"], as: "g") }
        harness.click(harness.middle("a"))
        #expect(harness.board.selection == ["a", "b"])
        harness.click(harness.middle("card"), .shift)
        #expect(harness.board.selection == ["a", "b", "card"])
        harness.click(harness.middle("b"), .shift)
        #expect(harness.board.selection == ["card"], "and Shift takes the whole group away")
    }

    @Test func aClickOnTwoThingsThatOverlapSelectsTheOneInFront() {
        let harness = board()
        harness.click(harness.middle("card"))
        #expect(harness.board.selection == ["card"])
        harness.click(CGPoint(x: 390, y: 290))
        #expect(harness.board.selection == ["under"], "where only the shape behind is")
    }

    @Test func aDragOnEmptyCanvasDrawsABoxAndSelectsWhatItTouches() {
        let harness = board()
        harness.drag(from: CGPoint(x: -20, y: -20), to: CGPoint(x: 250, y: 50), letGo: false)
        #expect(harness.board.box == CGRect(x: -20, y: -20, width: 270, height: 70))
        #expect(harness.board.selection == ["a", "b"])
        harness.board.pointerUp(at: CGPoint(x: 250, y: 50), modifiers: [])
        #expect(harness.board.box == nil)
        #expect(harness.board.selection == ["a", "b"])
        // With Shift, what it touches is added to what was selected.
        harness.drag(from: CGPoint(x: 350, y: 250), to: CGPoint(x: 420, y: 320), .shift)
        #expect(harness.board.selection == ["a", "b", "under", "card"])
        // A box that touches nothing selects nothing.
        harness.drag(from: CGPoint(x: 0, y: 700), to: CGPoint(x: 40, y: 740))
        #expect(harness.board.selection.isEmpty)
        #expect(!harness.board.canUndo)
    }

    @Test func aDragOnASelectedThingMovesEverythingSelectedAndIsOneStep() {
        let harness = board()
        harness.board.select(["a", "b"])
        harness.drag(from: harness.middle("a"), to: CGPoint(x: 50, y: 250), .command)
        #expect(harness.frame("a").origin == CGPoint(x: 0, y: 200))
        #expect(harness.frame("b").origin == CGPoint(x: 200, y: 200))
        #expect(harness.board.selection == ["a", "b"])
        #expect(harness.changes >= 1)
        harness.board.undo()
        #expect(harness.frame("a").origin == .zero && harness.frame("b").origin == CGPoint(x: 200, y: 0), "one step for the whole drag")
        #expect(!harness.board.canUndo)
    }

    @Test func aDragOnAThingThatIsNotSelectedSelectsItAndMovesIt() {
        let harness = board()
        harness.board.select(["b"])
        harness.drag(from: harness.middle("a"), to: CGPoint(x: 50, y: 650), .command)
        #expect(harness.board.selection == ["a"])
        #expect(harness.frame("a").origin == CGPoint(x: 0, y: 600))
        #expect(harness.frame("b").origin == CGPoint(x: 200, y: 0))
    }

    @Test func aDragSnapsToAnotherThingsEdgeAndShowsTheLineAndCommandTurnsItOff() {
        let harness = board()
        // Down by 196: four points short of lining its top up with the card's, at 300... no: with the shape behind, at 280.
        harness.drag(from: harness.middle("a"), to: CGPoint(x: 50, y: 50 + 277), letGo: false)
        #expect(harness.frame("a").minY == 280, "three points short, and it catches")
        #expect(!harness.board.guides.isEmpty)
        harness.board.pointerUp(at: CGPoint(x: 50, y: 327), modifiers: [])
        #expect(harness.board.guides.isEmpty, "the line goes when the drag ends")
        harness.board.undo()
        // With Command held it goes where the pointer says.
        harness.drag(from: harness.middle("a"), to: CGPoint(x: 50, y: 327), .command)
        #expect(harness.frame("a").minY == 277)
    }

    @Test func snappingReachesSixPointsOnTheScreenWhateverTheZoom() {
        func dragged(at zoom: CGFloat) -> CGFloat {
            let harness = BoardHarness([
                boardShape("a", CGRect(x: 0, y: 0, width: 100, height: 100)),
                boardShape("below", CGRect(x: 0, y: 300, width: 100, height: 100)),
            ])
            harness.board.zoom(to: zoom, around: nil)
            // Its bottom edge comes to ten board points short of the other's top.
            harness.drag(from: harness.middle("a"), to: CGPoint(x: 50, y: 240))
            return harness.frame("a").maxY
        }
        #expect(dragged(at: 1) == 290, "ten points on the screen is out of reach")
        #expect(dragged(at: 0.5) == 300, "at half size it is five on the screen, and catches")
    }

    @Test func optionDragMovesACopyAndLeavesTheOriginal() {
        let harness = board()
        harness.drag(from: harness.middle("a"), to: CGPoint(x: 50, y: 650), [.option, .command])
        #expect(harness.board.document.items.count == 5)
        #expect(harness.frame("a").origin == .zero, "the original stays")
        let copy = harness.board.selection
        #expect(copy.count == 1 && copy != ["a"])
        #expect(harness.frame(copy.first ?? "").origin == CGPoint(x: 0, y: 600))
        harness.board.undo()
        #expect(harness.board.document.items.count == 4, "making the copy and moving it are one step")
    }

    @Test func aClickThatDoesNotMoveIsNotAStep() {
        let harness = board()
        harness.click(harness.middle("a"))
        harness.board.pointerDown(at: harness.middle("a"), modifiers: [], clicks: 1)
        harness.board.pointerDragged(to: CGPoint(x: 51, y: 51), modifiers: [])
        harness.board.pointerUp(at: CGPoint(x: 51, y: 51), modifiers: [])
        #expect(harness.frame("a").origin == .zero, "a shake of the hand is not a drag")
        #expect(!harness.board.canUndo)
        #expect(harness.changes == 0)
    }

    @Test func aCardsSideHandleSetsItsWidthAndItsBottomHandleItsLeastHeight() throws {
        let harness = board()
        harness.click(harness.middle("card"))
        let frame = harness.frame("card")
        #expect(harness.board.handlePoints().count == 8)
        let right = CGPoint(x: frame.maxX, y: frame.midY)
        #expect(harness.board.handle(at: right) == .side(.right))
        harness.drag(from: right, to: CGPoint(x: frame.maxX + 100, y: frame.midY), .command)
        #expect(harness.frame("card").width == 300)
        #expect(harness.frame("card").minX == 400)
        #expect(harness.board.view(of: "card")?.frame.width == 300)

        let bottom = CGPoint(x: harness.frame("card").midX, y: harness.frame("card").maxY)
        harness.drag(from: bottom, to: CGPoint(x: bottom.x, y: 300 + 260), .command)
        #expect(harness.frame("card").height == 260)
        guard case .card(let stored, _, _) = try #require(harness.board.document.item("card")).kind else { return }
        #expect(stored.height == 260, "kept as the least it may be")
        // Pulled shorter than its text, it is as tall as its text.
        harness.drag(from: CGPoint(x: bottom.x, y: 560), to: CGPoint(x: bottom.x, y: 305), .command)
        #expect(harness.frame("card").height > 30)
    }

    @Test func aShapeIsSizedByACornerAndKeepsItsProportionsWithShift() {
        let harness = board()
        harness.click(harness.middle("b"))
        #expect(harness.board.handle(at: CGPoint(x: 300, y: 100)) == .corner(top: false, left: false))
        harness.drag(from: CGPoint(x: 300, y: 100), to: CGPoint(x: 400, y: 150), .command)
        #expect(harness.frame("b") == CGRect(x: 200, y: 0, width: 200, height: 150))
        // From the top left, the bottom right stays where it is.
        harness.drag(from: CGPoint(x: 200, y: 0), to: CGPoint(x: 150, y: -50), .command)
        #expect(harness.frame("b") == CGRect(x: 150, y: -50, width: 250, height: 200))
        // With Shift it keeps its shape: five wide to four tall.
        harness.drag(from: CGPoint(x: 400, y: 150), to: CGPoint(x: 650, y: 150), [.shift, .command])
        #expect(harness.frame("b") == CGRect(x: 150, y: -50, width: 500, height: 400))
    }

    @Test func aThingIsNeverSizedSmallerThanFortyPoints() {
        let harness = board()
        harness.click(harness.middle("a"))
        harness.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: -300, y: -300), .command)
        #expect(harness.frame("a") == CGRect(x: 0, y: 0, width: 40, height: 40))
        // Nor turned inside out from the other side.
        harness.drag(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 500, y: 500), .command)
        #expect(harness.frame("a") == CGRect(x: 0, y: 0, width: 40, height: 40))
    }

    @Test func twoThingsSelectedHaveNoHandles() {
        let harness = board()
        harness.board.select(["a", "b"])
        #expect(harness.board.handlePoints().isEmpty)
        #expect(harness.board.handle(at: CGPoint(x: 100, y: 100)) == nil)
        harness.board.select(["a"])
        #expect(harness.board.handle(at: CGPoint(x: 100, y: 100)) == .corner(top: false, left: false))
        #expect(harness.board.handle(at: CGPoint(x: 50, y: 50)) == nil)
    }

    @Test func anArrowsEndIsDraggedOntoAThingAndOffIt() throws {
        let harness = BoardHarness([
            boardShape("a", CGRect(x: 0, y: 0, width: 100, height: 100)),
            boardShape("b", CGRect(x: 300, y: 0, width: 100, height: 100)),
            boardArrow("arrow", .item("a"), .point(CGPoint(x: 200, y: 300))),
        ])
        harness.click(CGPoint(x: 150, y: 200), clicks: 1)
        harness.board.select(["arrow"])
        #expect(harness.board.handle(at: CGPoint(x: 200, y: 300)) == .arrowEnd(from: false))
        harness.drag(from: CGPoint(x: 200, y: 300), to: CGPoint(x: 350, y: 50), letGo: false)
        #expect(harness.board.joinTarget == "b", "what it would join is outlined")
        harness.board.pointerUp(at: CGPoint(x: 350, y: 50), modifiers: [])
        #expect(harness.board.joinTarget == nil)
        #expect(harness.board.document.item("arrow")?.kind == .arrow(from: .item("a"), to: .item("b"), heads: .end, color: .gray))

        // And off again, onto nothing.
        let ends = try #require(harness.board.document.ends(ofArrow: "arrow", harness.board.layout))
        harness.drag(from: ends.to, to: CGPoint(x: 200, y: 400))
        #expect(harness.board.document.item("arrow")?.kind == .arrow(from: .item("a"), to: .point(CGPoint(x: 200, y: 400)), heads: .end, color: .gray))
        harness.board.undo()
        harness.board.undo()
        #expect(harness.board.document.item("arrow")?.kind == .arrow(from: .item("a"), to: .point(CGPoint(x: 200, y: 300)), heads: .end, color: .gray))
    }

    @Test func aBoardThatCannotBeChangedIsSelectedInAndNotMoved() {
        let harness = board()
        harness.board.isEditable = false
        harness.drag(from: harness.middle("a"), to: CGPoint(x: 50, y: 650), .command)
        #expect(harness.board.selection == ["a"])
        #expect(harness.frame("a").origin == .zero)
        #expect(harness.board.handlePoints().isEmpty, "and offers no handles to size it by")
    }

    @Test func aDoubleClickOnALinkOpensItsNoteAndWithCommandBesideIt() {
        let harness = BoardHarness([boardLink("link", 0, 0, to: "note-1")])
        harness.click(CGPoint(x: 20, y: 20), clicks: 2)
        harness.click(CGPoint(x: 20, y: 20), .command, clicks: 2)
        #expect(harness.opened == ["note-1", "note-1"])
        #expect(harness.openedBeside == [false, true])
        #expect(harness.changes == 0)
    }

    @Test func spaceHeldWithADragPansAndSelectsNothing() {
        let harness = board()
        let before = harness.visible.origin
        harness.board.isSpaceDown = true
        harness.drag(from: harness.middle("a"), to: CGPoint(x: 150, y: 80), steps: 1)
        harness.board.isSpaceDown = false
        #expect(harness.visible.origin == CGPoint(x: before.x - 100, y: before.y - 30))
        #expect(harness.board.selection.isEmpty)
        #expect(harness.board.box == nil)
        #expect(harness.frame("a").origin == .zero)
    }

    @Test func commandWithTheScrollWheelZoomsAboutThePointer() {
        let harness = board()
        harness.board.actualSize()
        let point = CGPoint(x: 100, y: 100)
        let before = harness.board.canvas.convert(point, to: harness.board.scrollView)
        harness.board.scrollZoom(by: 0.5, at: point)
        #expect(harness.board.zoom == 1.5)
        let after = harness.board.canvas.convert(point, to: harness.board.scrollView)
        #expect(abs(after.x - before.x) < 1 && abs(after.y - before.y) < 1, "the point under the pointer stays under it")
        harness.board.scrollZoom(by: -10, at: point)
        #expect(harness.board.zoom == 0.1)
    }

    @Test func aRealMouseDownOnTheCanvasLandsWhereItIs() throws {
        let harness = board()
        harness.board.actualSize()
        let canvas = harness.board.canvas
        func event(_ type: NSEvent.EventType, at board: CGPoint) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: canvas.convert(board, to: nil), modifierFlags: [], timestamp: 0,
                windowNumber: harness.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        let place = harness.middle("b")
        canvas.mouseDown(with: try event(.leftMouseDown, at: place))
        canvas.mouseUp(with: try event(.leftMouseUp, at: place))
        #expect(harness.board.selection == ["b"])
        #expect(harness.window.firstResponder === canvas, "and the canvas has the keyboard")
    }

    // MARK: The tools that make things

    private func empty() -> BoardHarness { BoardHarness(#"{"type":"doc"}"#) }

    @Test func theCardToolMakesACardAtAClickAndAsWideAsADrag() throws {
        let harness = empty()
        harness.board.tool = .card
        harness.click(CGPoint(x: 100, y: 120))
        let first = try #require(harness.board.document.items.first)
        #expect(first.kind == .card(frame: CGRect(x: 100, y: 120, width: 320, height: 0), color: nil, blocks: []))
        #expect(harness.board.selection == [first.id])
        #expect(harness.board.tool == .select, "one thing made, and the tool is put down")
        #expect(harness.board.view(of: first.id) is WhiteboardCardView)

        harness.board.tool = .card
        harness.drag(from: CGPoint(x: 0, y: 400), to: CGPoint(x: 500, y: 430))
        #expect(harness.board.document.items.count == 2)
        #expect(harness.board.document.items[1].kind == .card(frame: CGRect(x: 0, y: 400, width: 500, height: 0), color: nil, blocks: []))
        // Dragged the other way, it is still where the drag was.
        harness.board.tool = .card
        harness.drag(from: CGPoint(x: 900, y: 900), to: CGPoint(x: 700, y: 880))
        #expect(harness.board.document.items[2].kind == .card(frame: CGRect(x: 700, y: 880, width: 200, height: 0), color: nil, blocks: []))
    }

    @Test func theStickyToolMakesAYellowSquare() throws {
        let harness = empty()
        harness.board.tool = .sticky
        harness.click(CGPoint(x: 50, y: 60))
        #expect(harness.board.document.items.first?.kind == .card(frame: CGRect(x: 50, y: 60, width: 200, height: 200), color: .yellow, blocks: []))
        #expect(harness.board.tool == .select)
        harness.board.stickyColor = .pink
        harness.board.tool = .sticky
        harness.click(CGPoint(x: 400, y: 60))
        #expect(harness.board.document.items.last?.kind.cardColor == .pink)
        #expect(harness.frame(harness.board.document.items[0].id).height == 200)
    }

    @Test func aShapeIsMadeByADragOrAtItsUsualSizeByAClick() throws {
        let harness = empty()
        harness.board.color = .teal
        harness.board.tool = .shape(.ellipse)
        // Up and to the left: its frame is still the right way round.
        harness.drag(from: CGPoint(x: 300, y: 300), to: CGPoint(x: 100, y: 150), letGo: false)
        #expect(harness.board.document.items.count == 1, "it is seen as it is dragged out")
        harness.board.pointerUp(at: CGPoint(x: 100, y: 150), modifiers: [])
        let made = try #require(harness.board.document.items.first)
        #expect(made.kind == .shape(frame: CGRect(x: 100, y: 150, width: 200, height: 150), shape: .ellipse, color: .teal))
        #expect(harness.board.selection == [made.id])
        #expect(harness.board.tool == .select)

        harness.board.tool = .shape(.diamond)
        harness.click(CGPoint(x: 500, y: 500))
        #expect(harness.board.document.items.last?.kind == .shape(frame: CGRect(x: 420, y: 450, width: 160, height: 100), shape: .diamond, color: .teal))
    }

    @Test func anArrowIsDrawnFromOneThingToAnotherAndJoinsThem() throws {
        let harness = BoardHarness([
            boardShape("a", CGRect(x: 0, y: 0, width: 100, height: 100)), boardShape("b", CGRect(x: 300, y: 0, width: 100, height: 100)),
        ])
        harness.board.color = .purple
        harness.board.tool = .arrow
        harness.drag(from: harness.middle("a"), to: harness.middle("b"), letGo: false)
        #expect(harness.board.joinTarget == "b")
        harness.board.pointerUp(at: harness.middle("b"), modifiers: [])
        #expect(harness.board.joinTarget == nil)
        let arrow = try #require(harness.board.document.items.last)
        #expect(arrow.kind == .arrow(from: .item("a"), to: .item("b"), heads: .end, color: .purple))
        #expect(harness.board.selection == [arrow.id])
        #expect(harness.board.tool == .select)
        // It is drawn from edge to edge.
        let ends = try #require(harness.board.document.ends(of: arrow, harness.board.layout))
        #expect(ends.from == CGPoint(x: 100, y: 50) && ends.to == CGPoint(x: 300, y: 50))
    }

    @Test func anArrowLetGoOnNothingEndsAtAPoint() {
        let harness = BoardHarness([boardShape("a", CGRect(x: 0, y: 0, width: 100, height: 100))])
        harness.board.tool = .arrow
        harness.drag(from: harness.middle("a"), to: CGPoint(x: 600, y: 600))
        #expect(harness.board.document.items.last?.kind == .arrow(from: .item("a"), to: .point(CGPoint(x: 600, y: 600)), heads: .end, color: .gray))
        harness.board.tool = .arrow
        harness.drag(from: CGPoint(x: 200, y: 700), to: CGPoint(x: 400, y: 750))
        #expect(harness.board.document.items.last?.kind == .arrow(from: .point(CGPoint(x: 200, y: 700)), to: .point(CGPoint(x: 400, y: 750)), heads: .end, color: .gray))
        // An arrow does not join a thing to itself.
        harness.board.tool = .arrow
        harness.drag(from: CGPoint(x: 20, y: 20), to: CGPoint(x: 80, y: 80))
        #expect(harness.board.document.items.last?.kind == .arrow(from: .item("a"), to: .point(CGPoint(x: 80, y: 80)), heads: .end, color: .gray))
    }

    @Test func anArrowTooShortToSeeIsNotMade() {
        let harness = empty()
        harness.board.tool = .arrow
        harness.click(CGPoint(x: 50, y: 50))
        #expect(harness.board.document.items.isEmpty)
        #expect(!harness.board.canUndo, "and nothing is left to undo")
        #expect(harness.board.tool == .arrow, "the tool is still in hand for another try")
        harness.drag(from: CGPoint(x: 50, y: 50), to: CGPoint(x: 54, y: 53))
        #expect(harness.board.document.items.isEmpty)
        #expect(!harness.board.canUndo)
        #expect(harness.changes == 0 || harness.board.document.items.isEmpty)
    }

    @Test func thePenDrawsAStrokeThinnedWhenItIsLiftedAndStaysThePen() throws {
        let harness = empty()
        harness.board.color = .red
        harness.board.tool = .pen
        harness.drag(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 200, y: 0), steps: 40, letGo: false)
        guard case .ink(let drawing, _, _) = try #require(harness.board.document.items.first).kind else {
            Issue.record("a stroke is there while it is drawn")
            return
        }
        #expect(drawing.count == 41)
        harness.board.pointerUp(at: CGPoint(x: 200, y: 0), modifiers: [])
        #expect(harness.board.document.items.first?.kind == .ink(points: [CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 0)], width: 3, color: .red))
        #expect(harness.board.tool == .pen, "the pen stays in hand")
        #expect(harness.board.selection.isEmpty)
        harness.drag(from: CGPoint(x: 0, y: 50), to: CGPoint(x: 200, y: 90), steps: 10)
        #expect(harness.board.document.items.count == 2)
        // A touch of the pen is a dot.
        harness.click(CGPoint(x: 300, y: 300))
        #expect(harness.board.document.items.last?.kind == .ink(points: [CGPoint(x: 300, y: 300)], width: 3, color: .red))
        harness.board.undo()
        harness.board.undo()
        #expect(harness.board.document.items.count == 1, "each stroke is a step")
    }

    @Test func aDoubleClickOnEmptyCanvasMakesACard() throws {
        let harness = empty()
        harness.click(CGPoint(x: 240, y: 160), clicks: 2)
        let card = try #require(harness.board.document.items.first)
        #expect(card.kind == .card(frame: CGRect(x: 240, y: 160, width: 320, height: 0), color: nil, blocks: []))
        #expect(harness.board.selection == [card.id])
    }

    @Test func eachThingMadeIsOneStep() {
        let harness = empty()
        harness.board.tool = .shape(.rectangle)
        harness.drag(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 200, y: 100), steps: 8)
        harness.board.undo()
        #expect(harness.board.document.items.isEmpty)
        #expect(!harness.board.canUndo)
        harness.board.tool = .arrow
        harness.drag(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 200, y: 100), steps: 8)
        harness.board.undo()
        #expect(harness.board.document.items.isEmpty && !harness.board.canUndo)
        harness.board.tool = .sticky
        harness.click(CGPoint(x: 10, y: 10))
        harness.board.undo()
        #expect(harness.board.document.items.isEmpty && !harness.board.canUndo)
        harness.board.redo()
        #expect(harness.board.document.items.count == 1)
    }

    @Test func aBoardThatCannotBeChangedMakesNothing() {
        let harness = empty()
        harness.board.tool = .card
        harness.board.isEditable = false
        harness.click(CGPoint(x: 10, y: 10))
        harness.click(CGPoint(x: 10, y: 10), clicks: 2)
        harness.board.tool = .pen
        harness.drag(from: .zero, to: CGPoint(x: 100, y: 100))
        #expect(harness.board.document.items.isEmpty)
    }
}
