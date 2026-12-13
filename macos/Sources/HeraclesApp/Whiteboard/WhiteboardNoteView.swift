import HeraclesCore
import SwiftUI

/// A whiteboard in a pane: its canvas, as wide and as tall as the pane.
struct WhiteboardNoteView: View {
    @Environment(AppModel.self) private var model
    let note: Note
    let workspace: Workspace
    let leafID: String
    @State private var coordinator: WhiteboardCoordinator?

    var body: some View {
        Group {
            if let coordinator {
                VStack(spacing: 0) {
                    WhiteboardBar(board: coordinator.board, editable: !note.trashed)
                    Divider()
                    WhiteboardHolder(view: coordinator.board.scrollView)
                }
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // On first showing, and when the pane shows another board.
        .task(id: note.id) { show() }
        // Another window, or another pane of this one, saved the board.
        .onChange(of: model.documentChange(for: note.id)) { show() }
        .onChange(of: note.trashed) { show() }
        .onChange(of: model.library) { coordinator?.libraryChanged() }
        .onDisappear { coordinator?.leave() }
    }

    private func show() {
        let coordinator = coordinator ?? WhiteboardCoordinator(model: model)
        if self.coordinator == nil { self.coordinator = coordinator }
        coordinator.onFocus = { [workspace, leafID] in workspace.tree.focus(leafID) }
        coordinator.onOpen = { [workspace, leafID] noteID, beside in
            workspace.tree.focus(leafID)
            workspace.open(noteID, inSplit: beside ? .right : nil)
        }
        coordinator.placeFor = { [workspace] in workspace.boardPlaces[$0] }
        coordinator.keepPlace = { [workspace] in workspace.boardPlaces[$0] = $1 }
        coordinator.onTableContext = { [workspace, leafID] context in
            // The menu bar is about the pane with the keyboard.
            if workspace.tree.focusedLeafID == leafID, workspace.tableContext != context {
                workspace.tableContext = context
            }
        }
        coordinator.show(noteID: note.id, editable: !note.trashed, change: model.documentChange(for: note.id))
    }
}

/// The bar over a board's canvas. (Filled in with the part on the bar.)
struct WhiteboardBar: View {
    let board: WhiteboardController
    let editable: Bool

    var body: some View {
        EmptyView()
    }
}

/// Puts the board's own scroll view in the pane.
private struct WhiteboardHolder: NSViewRepresentable {
    let view: NSScrollView

    func makeNSView(context: Context) -> NSScrollView { view }

    func updateNSView(_ view: NSScrollView, context: Context) {}
}
