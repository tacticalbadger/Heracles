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
        .onDisappear {
            coordinator?.leave()
            if workspace.boards[leafID]?.board === coordinator?.board { workspace.register(nil, in: leafID) }
        }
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
        workspace.register(coordinator.board, in: leafID)
    }
}

/// The bar over a board's canvas: the tools, the colour, and the zoom.
struct WhiteboardBar: View {
    let board: WhiteboardController
    let editable: Bool

    private static let shapes: [BoardTool] = [.shape(.rectangle), .shape(.ellipse), .shape(.diamond)]

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                toolButton(.select)
                toolButton(.card)
                toolButton(.sticky)
                shapeMenu
                toolButton(.arrow)
                toolButton(.pen)
            }
            colorMenu
            Spacer(minLength: 12)
            HStack(spacing: 4) {
                Button("Zoom Out", systemImage: "minus.magnifyingglass") { board.perform(.zoomOut) }
                    .help("Zoom out")
                Text("\(Int((board.zoom * 100).rounded()))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44)
                    .accessibilityLabel("Zoom")
                Button("Zoom In", systemImage: "plus.magnifyingglass") { board.perform(.zoomIn) }
                    .help("Zoom in")
                Button("Zoom to Fit", systemImage: "arrow.up.left.and.arrow.down.right") { board.perform(.zoomToFit) }
                    .help("Show the whole board")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(.horizontal, 32)
        .padding(.vertical, 6)
    }

    private func isChosen(_ tool: BoardTool) -> Bool { board.tool == tool }

    private func toolButton(_ tool: BoardTool) -> some View {
        Button(tool.title, systemImage: tool.symbol) { board.perform(.tool(tool)) }
            .frame(width: 28, height: 24)
            .background(isChosen(tool) ? Color.accentColor.opacity(0.22) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
            .help("\(tool.title) (\(tool.key))")
            .disabled(!editable)
            .accessibilityAddTraits(isChosen(tool) ? .isSelected : [])
    }

    /// The three shapes under one button, which shows the one in hand, or
    /// the one last in hand.
    private var shapeMenu: some View {
        let chosen = Self.shapes.first(where: isChosen)
        return Menu {
            ForEach(Self.shapes, id: \.name) { shape in
                Button("\(shape.title) (\(shape.key))", systemImage: shape.symbol) { board.perform(.tool(shape)) }
            }
        } label: {
            Label("Shape", systemImage: (chosen ?? Self.shapes[0]).symbol)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .labelStyle(.iconOnly)
        .frame(width: 30, height: 24)
        .background(chosen != nil ? Color.accentColor.opacity(0.22) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
        .help("Shape (R, O, D)")
        .disabled(!editable)
    }

    /// The colour of what is selected, and of what is made next.
    private var colorMenu: some View {
        Menu {
            ForEach(BoardColor.allCases, id: \.self) { color in
                Button(color.title) { board.perform(.color(color)) }
            }
            Divider()
            Button("None") { board.perform(.color(nil)) }
                .disabled(!board.canPerform(.color(nil)))
        } label: {
            Label {
                Text("Colour")
            } icon: {
                // The colour the tool in hand makes next.
                Image(systemName: "circle.fill")
                    .foregroundStyle(Color(nsColor: (board.tool == .sticky ? board.stickyColor : board.color).nsColor))
            }
        }
        .menuStyle(.borderlessButton)
        .labelStyle(.iconOnly)
        .fixedSize()
        .help("The colour of what is selected, and of what is made next")
        .disabled(!editable)
    }
}

/// Puts the board's own scroll view in the pane.
private struct WhiteboardHolder: NSViewRepresentable {
    let view: NSScrollView

    func makeNSView(context: Context) -> NSScrollView { view }

    func updateNSView(_ view: NSScrollView, context: Context) {}
}
