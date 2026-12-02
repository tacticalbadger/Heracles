import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// The view that lies over a pane's note during a drag, asked about a drag
/// the way AppKit asks: in a window nobody sees, with a stand-in for the
/// drag. The view is 1000 by 600, and stands for the first pane.
@MainActor
struct PaneDropViewTests {
    let workspace: Workspace
    let window: NSWindow
    let view: PaneDropView
    let first: String

    /// One pane with two tabs, `a` and `b`. The tree takes any name for a
    /// note.
    init() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("heracles-pane-drop-tests-\(UUID().uuidString)")
        workspace = Workspace(model: try AppModel(store: try Store(dataDir: directory.path)))
        workspace.tree.open("a")
        workspace.tree.open("b")
        first = workspace.tree.focusedLeafID
        workspace.isDragHeld = { true }

        view = PaneDropView(workspace: workspace, leafID: first)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
    }

    /// A drag whose pointer is at a point measured from the view's top left.
    private func drag(at x: CGFloat, _ y: CGFloat) -> DragStandIn {
        let drag = DragStandIn("anything", as: .string)
        drag.draggingLocation = view.convert(NSPoint(x: x, y: y), to: nil)
        return drag
    }

    @Test func itIsMeasuredFromItsTopLeftAndTakesText() {
        #expect(view.bounds.size == NSSize(width: 1000, height: 600))
        #expect(view.isFlipped)
        #expect(view.registeredDraggedTypes == [.string])
    }

    @Test func aDragOverTheRightEdgeMayLandAndIsShown() {
        workspace.beginPaneDrag(.tab(leafID: first, noteID: "b"))
        #expect(view.draggingEntered(drag(at: 950, 300)) == .move)
        #expect(workspace.paneDropPlace == .beside(nodeID: first, side: .right))
        #expect(view.draggingUpdated(drag(at: 500, 20)) == .move)
        #expect(workspace.paneDropPlace == .beside(nodeID: first, side: .up), "the place follows the pointer")
    }

    @Test func lettingGoThereSplitsThePane() {
        workspace.beginPaneDrag(.tab(leafID: first, noteID: "b"))
        let over = drag(at: 950, 300)
        _ = view.draggingUpdated(over)
        #expect(view.performDragOperation(over))
        #expect(workspace.tree.leaves.map(\.tabs) == [["a"], ["b"]])
        #expect(workspace.tree.activeNoteID == "b")
        #expect(workspace.paneDrag == nil, "and the drag is over")
        #expect(workspace.paneDropPlace == nil)
    }

    @Test func aDragThatCannotLandIsRefused() {
        workspace.beginPaneDrag(.pane(leafID: first))
        #expect(view.draggingUpdated(drag(at: 20, 300)) == [])
        #expect(workspace.paneDropPlace == nil)
        #expect(!view.performDragOperation(drag(at: 20, 300)))
        #expect(workspace.tree.leaves.count == 1)
    }

    @Test func theMiddleOfItsOwnPaneRefusesATabThatIsAlreadyThere() {
        workspace.beginPaneDrag(.tab(leafID: first, noteID: "b"))
        #expect(view.draggingUpdated(drag(at: 500, 300)) == [], "b is the last tab already")
        workspace.beginPaneDrag(.tab(leafID: first, noteID: "a"))
        #expect(view.draggingUpdated(drag(at: 500, 300)) == .move, "a would go to the end")
        #expect(workspace.paneDropPlace == .tabs(leafID: first, index: nil))
    }

    @Test func leavingTheViewClearsWhatItShowed() {
        workspace.beginPaneDrag(.tab(leafID: first, noteID: "b"))
        _ = view.draggingEntered(drag(at: 950, 300))
        view.draggingExited(nil)
        #expect(workspace.paneDropPlace == nil)

        // What another view showed since is not this one's to clear.
        _ = view.draggingEntered(drag(at: 950, 300))
        workspace.hoverPaneDrag(at: .beside(nodeID: first, side: .down))
        view.draggingExited(nil)
        #expect(workspace.paneDropPlace == .beside(nodeID: first, side: .down))
    }

    @Test func withNoDragInFlightItTakesNothing() {
        #expect(view.draggingEntered(drag(at: 950, 300)) == [])
        #expect(!view.performDragOperation(drag(at: 950, 300)))
        #expect(workspace.tree.leaves.count == 1)
        #expect(workspace.paneDropPlace == nil)
    }

    @Test func theBottomBandLeadsBelowTheGroup() {
        let second = workspace.tree.split(first, .right, opening: "c")
        let third = workspace.tree.split(second, .right, opening: "d")
        let root = workspace.tree.root.id
        workspace.beginPaneDrag(.pane(leafID: third))

        #expect(view.draggingUpdated(drag(at: 500, 598)) == .move)
        #expect(workspace.paneDropPlace == .beside(nodeID: root, side: .down), "the last points of the edge are the whole row's")
        #expect(view.draggingUpdated(drag(at: 500, 500)) == .move)
        #expect(workspace.paneDropPlace == .beside(nodeID: first, side: .down), "further in, this pane's own")

        #expect(view.performDragOperation(drag(at: 500, 598)))
        guard case .split(let stacked) = workspace.tree.root, stacked.axis == .vertical, stacked.children.count == 2 else {
            Issue.record("expected two rows")
            return
        }
        #expect(stacked.children[1].id == third, "the dragged pane is the bottom row")
        #expect(workspace.tree.leaves.map(\.tabs) == [["a", "b"], ["c"], ["d"]])
    }

    @Test func aPaneThatHasGoneLeadsNowhereNew() {
        let second = workspace.tree.split(first, .right, opening: "c")
        workspace.beginPaneDrag(.pane(leafID: second))
        view.leafID = "gone"
        #expect(view.draggingUpdated(drag(at: 20, 300)) == [])
        #expect(!view.performDragOperation(drag(at: 20, 300)))
        #expect(workspace.tree.leaves.count == 2)
    }

    @Test func theGripsSymbolExists() {
        #expect(NSImage(systemSymbolName: PaneGrip.symbol, accessibilityDescription: nil) != nil)
    }
}
