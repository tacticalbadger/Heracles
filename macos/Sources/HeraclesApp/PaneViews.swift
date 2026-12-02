import HeraclesCore
import SwiftUI
import UniformTypeIdentifiers

/// The panes of a window, drawn from its tree: splits within splits, down
/// to the panes themselves.
struct PaneNodeView: View {
    let node: PaneNode
    let workspace: Workspace

    var body: some View {
        Group {
            switch node {
            case .leaf(let leaf):
                PaneLeafView(leaf: leaf, workspace: workspace)
            case .split(let split):
                PaneSplitView(split: split, workspace: workspace)
            }
        }
        // Where a pane or a tab being dragged would land, on this pane or
        // on this whole group of panes.
        .overlay { PaneDropTint(workspace: workspace, nodeID: node.id) }
    }
}

private struct PaneSplitView: View {
    let split: PaneSplit
    let workspace: Workspace
    /// The shares as they were when a divider drag began.
    @State private var ratiosAtDragStart: [Double]?

    private static let dividerThickness = PaneSplit.dividerThickness

    var body: some View {
        GeometryReader { geometry in
            let horizontal = split.axis == .horizontal
            let length = horizontal ? geometry.size.width : geometry.size.height
            let room = max(0, length - Self.dividerThickness * CGFloat(split.children.count - 1))
            let layout = horizontal ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                ForEach(Array(split.children.enumerated()), id: \.element.id) { index, child in
                    let share = room * (index < split.ratios.count ? split.ratios[index] : 0)
                    // Type-erased because a pane view contains pane views.
                    AnyView(PaneNodeView(node: child, workspace: workspace))
                        .frame(width: horizontal ? share : nil, height: horizontal ? nil : share)
                    if index < split.children.count - 1 {
                        divider(after: index, horizontal: horizontal, room: room)
                    }
                }
            }
        }
    }

    private func divider(after index: Int, horizontal: Bool, room: CGFloat) -> some View {
        Rectangle()
            .fill(.separator)
            .frame(width: horizontal ? Self.dividerThickness : nil, height: horizontal ? nil : Self.dividerThickness)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside {
                    (horizontal ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = ratiosAtDragStart ?? split.ratios
                        ratiosAtDragStart = start
                        guard room > 0, index + 1 < start.count else { return }
                        let moved = Double((horizontal ? drag.translation.width : drag.translation.height) / room)
                        workspace.tree.setRatios(split.id, PaneSplit.resized(start, divider: index, by: moved))
                    }
                    .onEnded { _ in ratiosAtDragStart = nil })
    }
}

private struct PaneLeafView: View {
    @Environment(AppModel.self) private var model
    let leaf: PaneLeaf
    let workspace: Workspace

    private var isFocused: Bool { workspace.tree.focusedLeafID == leaf.id }
    private var hasNeighbours: Bool { workspace.tree.leaves.count > 1 }

    var body: some View {
        VStack(spacing: 0) {
            // A pane with no tabs still has the row when it has neighbours:
            // the grip it is moved by is there.
            if !leaf.tabs.isEmpty || hasNeighbours {
                tabStrip
                Divider()
            }
            Group {
                if let note = leaf.activeTab.flatMap({ model.library.note($0) }) {
                    NoteDetailView(note: note, workspace: workspace, leafID: leaf.id)
                } else {
                    ContentUnavailableView(
                        "No Note Open", systemImage: "doc.text",
                        description: Text("Choose a note in the sidebar, or press ⌘K to find one."))
                        .contentShape(Rectangle())
                        .onTapGesture { workspace.tree.focus(leaf.id) }
                }
            }
            // Over the note while a pane or a tab is dragged, to take it.
            .overlay { PaneDropLayer(workspace: workspace, leafID: leaf.id) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var tabStrip: some View {
        HStack(spacing: 0) {
            if hasNeighbours {
                grip
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(leaf.tabs.enumerated()), id: \.element) { index, noteID in
                        if let note = model.library.note(noteID) {
                            tab(note, at: index)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The focused pane's strip is tinted when there is more than one pane.
        .background(isFocused && hasNeighbours ? AnyShapeStyle(.tint.opacity(0.08)) : AnyShapeStyle(.clear))
        .onDrop(of: [.text], isTargeted: isOver(.tabs(leafID: leaf.id, index: nil))) { carried in
            take(carried, at: .tabs(leafID: leaf.id, index: nil))
        }
    }

    /// Something was let go on this pane's row of tabs. The window knows
    /// what is being dragged. If it has lost track, the text the drop
    /// carries says, as it did before the window kept track at all.
    private func take(_ carried: [NSItemProvider], at place: PaneDropPlace) -> Bool {
        if workspace.paneDrag != nil { return workspace.dropPaneDrag(at: place) }
        guard let text = carried.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        _ = text.loadObject(ofClass: NSString.self) { [workspace] object, _ in
            guard let text = object as? String else { return }
            Task { @MainActor in workspace.dropPaneDrag(carried: text, at: place) }
        }
        return true
    }

    /// What the pane is picked up by, with every tab in it. There is one
    /// only when there is somewhere else for the pane to go.
    private var grip: some View {
        Image(systemName: PaneGrip.symbol)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(width: 22, height: 24)
            .padding(.leading, 6)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .onTapGesture { workspace.tree.focus(leaf.id) }
            .help("Drag to move this pane")
            .accessibilityLabel("Move Pane")
            .onDrag { carry(.pane(leafID: leaf.id)) }
    }

    /// A drag begins: the window is told what is dragged, and the drag
    /// carries it as text.
    private func carry(_ drag: PaneDrag) -> NSItemProvider {
        workspace.beginPaneDrag(drag)
        return NSItemProvider(object: drag.text as NSString)
    }

    /// Whether a drag is over a place in this pane's row of tabs: shown
    /// while it is, if it may land there.
    private func isOver(_ place: PaneDropPlace) -> Binding<Bool> {
        Binding(
            get: { workspace.paneDropPlace == place },
            set: { over in
                if over {
                    workspace.hoverPaneDrag(at: place)
                } else {
                    workspace.leavePaneDrop(place)
                }
            })
    }

    private func tab(_ note: Note, at index: Int) -> some View {
        let isActive = leaf.activeTab == note.id
        return HStack(spacing: 4) {
            NoteLabel(note: note)
                .font(.callout)
                .foregroundStyle(isActive ? .primary : .secondary)
            Button {
                workspace.tree.closeTab(note.id, in: leaf.id)
            } label: {
                Image(systemName: "xmark").font(.caption2)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Close tab")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(isActive ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture { workspace.tree.activate(note.id, in: leaf.id) }
        .onDrag { carry(.tab(leafID: leaf.id, noteID: note.id)) }
        .onDrop(of: [.text], isTargeted: isOver(.tabs(leafID: leaf.id, index: index))) { carried in
            take(carried, at: .tabs(leafID: leaf.id, index: index))
        }
        .contextMenu {
            Button("Split Right") { workspace.tree.split(leaf.id, .right, opening: note.id) }
            Button("Split Down") { workspace.tree.split(leaf.id, .down, opening: note.id) }
            Button("Split Left") { workspace.tree.split(leaf.id, .left, opening: note.id) }
            Button("Split Up") { workspace.tree.split(leaf.id, .up, opening: note.id) }
            Divider()
            Button("Close Tab") { workspace.tree.closeTab(note.id, in: leaf.id) }
            Button("Close Other Tabs") {
                for other in leaf.tabs where other != note.id {
                    workspace.tree.closeTab(other, in: leaf.id)
                }
            }
            if hasNeighbours {
                Button("Close Pane") { workspace.tree.closeLeaf(leaf.id) }
            }
        }
    }
}

/// A tab being dragged, carried as text so it can cross between panes. A
/// pane is carried the same way: see `PaneDrag`.
struct TabDrag: Equatable {
    var leafID: String
    var noteID: String

    private static let prefix = "heracles-tab:"

    init(leafID: String, noteID: String) {
        self.leafID = leafID
        self.noteID = noteID
    }

    init?(text: String) {
        guard text.hasPrefix(Self.prefix) else { return nil }
        let parts = text.dropFirst(Self.prefix.count).split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        self.init(leafID: parts[0], noteID: parts[1])
    }

    var text: String { "\(Self.prefix)\(leafID)|\(noteID)" }
}
