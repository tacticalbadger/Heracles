import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// The mouse button, for a test to press and let go.
@MainActor
private final class MouseButton {
    var isDown = false
}

/// A drag over one window's panes, from its beginning to its end.
@MainActor
struct PaneDragTests {
    let workspace: Workspace
    let first: String
    let second: String

    /// Two panes side by side, `a` in the first and `b` in the second. The
    /// tree takes any name for a note.
    init() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("heracles-pane-drag-tests-\(UUID().uuidString)")
        workspace = Workspace(model: try AppModel(store: try Store(dataDir: directory.path)))
        workspace.tree.open("a")
        first = workspace.tree.focusedLeafID
        second = workspace.tree.split(first, .right, opening: "b")
        // No test holds a mouse button down. Each says what it would find.
        workspace.isDragHeld = { true }
    }

    private var below: PaneDropPlace { .beside(nodeID: workspace.tree.root.id, side: .down) }

    private var isStacked: Bool {
        if case .split(let root) = workspace.tree.root { root.axis == .vertical } else { false }
    }

    @Test func aDragBeginsHoversAndLands() {
        #expect(workspace.paneDrag == nil)
        workspace.beginPaneDrag(.pane(leafID: second))
        #expect(workspace.paneDrag == .pane(leafID: second))
        #expect(workspace.paneDropPlace == nil)

        let place = below
        #expect(workspace.hoverPaneDrag(at: place))
        #expect(workspace.paneDropPlace == place)
        #expect(workspace.tree.leaves.map(\.id) == [first, second], "nothing moves until it is let go")

        #expect(workspace.dropPaneDrag(at: place))
        #expect(isStacked)
        #expect(workspace.tree.focusedLeafID == second)
        #expect(workspace.paneDrag == nil)
        #expect(workspace.paneDropPlace == nil)
    }

    @Test func aPlaceItCannotLandIsNotShown() {
        workspace.beginPaneDrag(.pane(leafID: second))
        #expect(workspace.hoverPaneDrag(at: below))
        #expect(!workspace.hoverPaneDrag(at: .beside(nodeID: second, side: .left)))
        #expect(workspace.paneDropPlace == nil, "and what was shown before is not left showing")
    }

    @Test func leavingClearsOnlyItsOwnPlace() {
        workspace.beginPaneDrag(.pane(leafID: second))
        let place = below
        workspace.hoverPaneDrag(at: place)
        workspace.leavePaneDrop(.tabs(leafID: first, index: nil))
        #expect(workspace.paneDropPlace == place, "another place was entered before this one was left")
        workspace.leavePaneDrop(place)
        #expect(workspace.paneDropPlace == nil)
    }

    @Test func withNoDragInFlightNothingHoversOrLands() {
        let before = workspace.tree
        #expect(!workspace.hoverPaneDrag(at: below))
        #expect(workspace.paneDropPlace == nil)
        #expect(!workspace.dropPaneDrag(at: below))
        #expect(workspace.tree == before)
    }

    @Test func aRefusedDropStillEndsTheDrag() {
        workspace.beginPaneDrag(.pane(leafID: second))
        let before = workspace.tree
        #expect(!workspace.dropPaneDrag(at: .beside(nodeID: second, side: .right)))
        #expect(workspace.tree == before)
        #expect(workspace.paneDrag == nil)
    }

    @Test func aDragLetGoElsewhereIsEnded() {
        let button = MouseButton()
        workspace.isDragHeld = { button.isDown }
        workspace.beginPaneDrag(.tab(leafID: first, noteID: "a"))
        workspace.hoverPaneDrag(at: .tabs(leafID: second, index: nil))

        workspace.watchPaneDrag()
        #expect(workspace.paneDrag != nil, "one look that finds the button up is not enough: the drop may be on its way")
        button.isDown = true
        workspace.watchPaneDrag()
        button.isDown = false
        workspace.watchPaneDrag()
        #expect(workspace.paneDrag != nil, "a look that found it down starts the count again")
        workspace.watchPaneDrag()
        #expect(workspace.paneDrag == nil)
        #expect(workspace.paneDropPlace == nil)
        #expect(workspace.tree.leaves.map(\.tabs) == [["a"], ["b"]], "and nothing moved")
    }

    @Test func aDragStillHeldIsLeftAlone() {
        workspace.beginPaneDrag(.pane(leafID: second))
        for _ in 0..<10 { workspace.watchPaneDrag() }
        #expect(workspace.paneDrag == .pane(leafID: second))
    }

    @Test func beginningAgainReplacesTheDrag() {
        workspace.beginPaneDrag(.pane(leafID: second))
        workspace.hoverPaneDrag(at: below)
        workspace.beginPaneDrag(.tab(leafID: first, noteID: "a"))
        #expect(workspace.paneDrag == .tab(leafID: first, noteID: "a"))
        #expect(workspace.paneDropPlace == nil)
    }

    @Test func aDropTheWindowLostTrackOfIsMadeFromWhatItCarries() {
        // No drag in flight: it was ended before the drop arrived. A row of
        // tabs then goes by the text the drop carries, as it always did.
        let end = PaneDropPlace.tabs(leafID: second, index: nil)
        #expect(!workspace.dropPaneDrag(carried: "some text", at: end))
        #expect(!workspace.dropPaneDrag(carried: CardDrag(taskID: "t").text, at: end), "a card is not a tab")
        #expect(
            !workspace.dropPaneDrag(carried: PaneDrag.tab(leafID: "elsewhere", noteID: "a").text, at: end),
            "nor is a tab from another window this window's to move")
        #expect(workspace.tree.leaves.map(\.tabs) == [["a"], ["b"]])

        #expect(workspace.dropPaneDrag(carried: PaneDrag.tab(leafID: first, noteID: "a").text, at: end))
        #expect(workspace.tree.leaves.map(\.tabs) == [["b", "a"]])
    }

    @Test func whatADropCarriesEndsADragStillInFlight() {
        workspace.beginPaneDrag(.pane(leafID: second))
        workspace.dropPaneDrag(carried: "some text", at: below)
        #expect(workspace.paneDrag == nil)
    }

    @Test func endingTwiceIsNothing() {
        workspace.beginPaneDrag(.pane(leafID: second))
        workspace.endPaneDrag()
        workspace.endPaneDrag()
        #expect(workspace.paneDrag == nil)
    }
}
