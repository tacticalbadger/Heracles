import AppKit
import SwiftUI

/// Lies over a pane's note while a pane or a tab is being dragged, and
/// takes the drop. It is there only for as long as the drag: a pane with
/// this over it takes no clicks.
///
/// An AppKit view, for two reasons. A note's text is an AppKit text view,
/// which would take a drag of text for itself before SwiftUI was asked. And
/// AppKit asks a view about a drag through calls a test can make.
final class PaneDropView: NSView {
    weak var workspace: Workspace?
    var leafID: String
    /// The place this view last had shown, to take back when the drag
    /// leaves it.
    private var shown: PaneDropPlace?

    init(workspace: Workspace, leafID: String) {
        self.workspace = workspace
        self.leafID = leafID
        super.init(frame: .zero)
        // A drag is carried as text (see `PaneDrag`).
        registerForDraggedTypes([.string])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PaneDropView is made in code")
    }

    /// Measured from the top left, as `PaneDropZones` measures.
    override var isFlipped: Bool { true }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { hover(sender) }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { hover(sender) }

    override func draggingExited(_ sender: NSDraggingInfo?) { leave() }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        shown = nil
        guard let workspace else { return false }
        return workspace.dropPaneDrag(at: place(under: sender))
    }

    /// Where a drag's pointer leads in this pane.
    private func place(under drag: NSDraggingInfo) -> PaneDropPlace {
        let point = convert(drag.draggingLocation, from: nil)
        return PaneDropZones.place(at: point, in: bounds.size, leafID: leafID) { [workspace, leafID] side in
            workspace?.tree.groups(around: leafID, on: side) ?? []
        }
    }

    private func hover(_ drag: NSDraggingInfo) -> NSDragOperation {
        let place = place(under: drag)
        guard let workspace, workspace.hoverPaneDrag(at: place) else {
            shown = nil
            return []
        }
        shown = place
        return .move
    }

    private func leave() {
        if let shown { workspace?.leavePaneDrop(shown) }
        shown = nil
    }
}

/// `PaneDropView` for one pane, in SwiftUI.
struct PaneDropCatcher: NSViewRepresentable {
    let workspace: Workspace
    let leafID: String

    func makeNSView(context: Context) -> PaneDropView {
        PaneDropView(workspace: workspace, leafID: leafID)
    }

    func updateNSView(_ view: PaneDropView, context: Context) {
        view.workspace = workspace
        view.leafID = leafID
    }
}

/// What lies over a pane's note: nothing, until a pane or a tab is being
/// dragged in this window.
struct PaneDropLayer: View {
    let workspace: Workspace
    let leafID: String

    var body: some View {
        if workspace.paneDrag != nil {
            PaneDropCatcher(workspace: workspace, leafID: leafID)
        }
    }
}

/// The tint over a pane or a split that shows where what is dragged would
/// land. It is drawn only during a drag, and takes no clicks and no drags:
/// what is under it has to be found through it.
struct PaneDropTint: View {
    let workspace: Workspace
    let nodeID: String

    var body: some View {
        if workspace.paneDrag != nil {
            GeometryReader { geometry in
                if let frame = PaneDropZones.tint(for: workspace.paneDropPlace, on: nodeID, in: geometry.size)?
                    .insetBy(dx: 3, dy: 3)
                {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(.tint.opacity(0.18))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.tint, lineWidth: 2))
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// What a pane is picked up by, at the start of its row of tabs.
enum PaneGrip {
    static let symbol = "arrow.up.and.down.and.arrow.left.and.right"
}

/// Marks a window's panes with the workspace they belong to. It has no
/// size and is never shown. The window check reaches a window only through
/// its views, and this is the view that says whose panes they are.
final class WorkspaceAnchorView: NSView {
    weak var workspace: Workspace?
}

struct WorkspaceAnchor: NSViewRepresentable {
    let workspace: Workspace

    func makeNSView(context: Context) -> WorkspaceAnchorView {
        let view = WorkspaceAnchorView()
        view.isHidden = true
        view.workspace = workspace
        return view
    }

    func updateNSView(_ view: WorkspaceAnchorView, context: Context) {
        view.workspace = workspace
    }
}
