import HeraclesCore
import SwiftUI

/// A mind map in a pane: its bar, and its canvas as wide and as tall as the
/// pane. Built as `WhiteboardNoteView` is.
struct MindMapNoteView: View {
    @Environment(AppModel.self) private var model
    let note: Note
    let workspace: Workspace
    let leafID: String
    @State private var coordinator: MindMapCoordinator?

    var body: some View {
        Group {
            if let coordinator {
                VStack(spacing: 0) {
                    MindMapBar(map: coordinator.map, editable: !note.trashed)
                    Divider()
                    MindMapHolder(view: coordinator.map.scrollView)
                }
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // On first showing, and when the pane shows another map.
        .task(id: note.id) { show() }
        // Another window, or another pane of this one, saved the map.
        .onChange(of: model.documentChange(for: note.id)) { show() }
        .onChange(of: note.trashed) { show() }
        .onChange(of: model.library) { coordinator?.libraryChanged() }
        .onDisappear {
            coordinator?.leave()
            if workspace.maps[leafID]?.map === coordinator?.map { workspace.registerMap(nil, in: leafID) }
        }
    }

    private func show() {
        let coordinator = coordinator ?? MindMapCoordinator(model: model)
        if self.coordinator == nil { self.coordinator = coordinator }
        coordinator.onFocus = { [workspace, leafID] in workspace.tree.focus(leafID) }
        coordinator.onOpen = { [workspace, leafID] noteID, beside in
            workspace.tree.focus(leafID)
            workspace.open(noteID, inSplit: beside ? .right : nil)
        }
        coordinator.placeFor = { [workspace] in workspace.mapPlaces[$0] }
        coordinator.keepPlace = { [workspace] in workspace.mapPlaces[$0] = $1 }
        coordinator.show(noteID: note.id, editable: !note.trashed, change: model.documentChange(for: note.id))
        workspace.registerMap(coordinator.map, in: leafID)
        // A map just made opens ready to type in its centre.
        if model.freshMindMap == note.id {
            model.freshMindMap = nil
            coordinator.map.typeInFreshCentre()
        }
    }
}

/// The bar over a map's canvas: what can be added, what a topic carries,
/// the colour, the shape, the look, the view and the zoom. Every button is
/// greyed out by the same answer the menus read.
struct MindMapBar: View {
    let map: MindMapController
    let editable: Bool

    var body: some View {
        VStack(spacing: 0) {
            tools
            // Find in Mind Map: a row of the bar of its own while it lasts,
            // so that it crowds none of the tools in a narrow pane.
            if map.isFinding {
                Divider()
                findRow
            }
        }
    }

    private var tools: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                button("Add Child", "arrow.turn.down.right", .addChild, help: "Add a child (Tab)")
                button("Add Sibling", "arrow.down.to.line", .addSibling, help: "Add a sibling (Return)")
            }
            HStack(spacing: 2) {
                button("Relationship", "point.topleft.down.to.point.bottomright.curvepath", .relationship,
                       help: "Draw a relationship from the selected topic")
                button("Boundary", "rectangle.dashed", .boundary, help: "Put a boundary round the selected topics")
                button("Summary", "curlybraces", .summary, help: "Sum up the selected topics")
            }
            HStack(spacing: 2) {
                button("Checkbox", "checkmark.square", .checkbox, help: "Give the selected topics a checkbox")
                button("Marker", "flag", .marker, help: "Add a marker")
                button("Note", "note.text", .note, help: "Write a note on the selected topic")
            }
            HStack(spacing: 2) {
                colorMenu
                shapeMenu
                lookMenu
            }
            viewSwitch
            Spacer(minLength: 12)
            HStack(spacing: 4) {
                Button("Zoom Out", systemImage: "minus.magnifyingglass") { map.perform(.zoomOut) }
                    .help("Zoom out")
                Text("\(Int((map.zoom * 100).rounded()))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44)
                    .accessibilityLabel("Zoom")
                Button("Zoom In", systemImage: "plus.magnifyingglass") { map.perform(.zoomIn) }
                    .help("Zoom in")
                Button("Zoom to Fit", systemImage: "arrow.up.left.and.arrow.down.right") { map.perform(.zoomToFit) }
                    .help("Show the whole map")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(.horizontal, 32)
        .padding(.vertical, 6)
    }

    /// Whether a command can be chosen now. Reading the map here observes
    /// what the answer depends on: the selection, the caret, the document.
    private func can(_ command: MapCommand) -> Bool {
        editable && map.canPerform(command)
    }

    private func button(_ title: String, _ symbol: String, _ command: MapCommand, help: String) -> some View {
        Button(title, systemImage: symbol) { map.perform(command) }
            .frame(width: 28, height: 24)
            .help(help)
            .disabled(!can(command))
    }

    /// The colour of every topic selected.
    private var colorMenu: some View {
        let shown = map.selection.lazy.compactMap { map.document.topics[$0] != nil ? map.document.color(of: $0) : nil }.first
        return Menu {
            ForEach(BoardColor.allCases, id: \.self) { color in
                Button(color.title) { map.perform(.color(color)) }
            }
            Divider()
            Button("None") { map.perform(.color(nil)) }
        } label: {
            Label {
                Text("Colour")
            } icon: {
                Image(systemName: "circle.fill")
                    .foregroundStyle(shown.map { Color(nsColor: $0.nsColor) } ?? Color.secondary)
            }
        }
        .menuStyle(.borderlessButton)
        .labelStyle(.iconOnly)
        .fixedSize()
        .help("The colour of the selected topics")
        .disabled(!can(.color(nil)))
    }

    /// The map's shape, or a branch's, with the one it has ticked.
    private var shapeMenu: some View {
        Menu {
            ForEach(MapStructure.menuOrder, id: \.self) { shape in
                Toggle(shape.title, isOn: Binding(get: { map.currentShape == shape }, set: { _ in map.perform(.shape(shape)) }))
            }
            Divider()
            Toggle("Same as the Map", isOn: Binding(get: { map.currentShape == nil }, set: { _ in map.perform(.shape(nil)) }))
                .disabled(!can(.shape(nil)))
        } label: {
            Label("Shape", systemImage: "rectangle.3.group")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .labelStyle(.iconOnly)
        .frame(width: 30, height: 24)
        .help("The shape of the map, or of the selected branch")
        .disabled(!can(.shape(.map)))
    }

    /// The look of the whole map.
    private var lookMenu: some View {
        Menu {
            ForEach(MapLookName.allCases, id: \.self) { look in
                Toggle(look.title, isOn: Binding(get: { map.document.look == look }, set: { _ in map.perform(.look(look)) }))
            }
        } label: {
            Label("Look", systemImage: "paintpalette")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .labelStyle(.iconOnly)
        .frame(width: 30, height: 24)
        .help("How the whole map is drawn")
        .disabled(!can(.look(.classic)))
    }

    /// The field, what it found, the one before and after, and Done. The
    /// field is the map's own, which takes the keyboard when Find is chosen.
    private var findRow: some View {
        HStack(spacing: 8) {
            MapFindFieldHolder(field: map.findField)
                .frame(minWidth: 140, idealWidth: 220, maxWidth: 260)
                .help("Find in this map. Return for the next, Shift-Return for the one before.")
            Text(map.foundCount)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()
            HStack(spacing: 2) {
                Button("Previous", systemImage: "chevron.up") { map.findNext(backward: true) }
                    .frame(width: 28, height: 24)
                    .help("The one before (Shift-Return)")
                Button("Next", systemImage: "chevron.down") { map.findNext() }
                    .frame(width: 28, height: 24)
                    .help("The next (Return)")
            }
            .labelStyle(.iconOnly)
            .disabled(map.found.isEmpty)
            Spacer(minLength: 12)
            Button("Done") { map.endFinding() }
                .help("Stop finding (Escape)")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 32)
        .padding(.vertical, 6)
    }

    /// The map, or the same topics as an outline.
    private var viewSwitch: some View {
        let isOutline = map.isOutline
        return Picker("View", selection: Binding(get: { isOutline }, set: { map.perform(.outline($0)) })) {
            Label("Map", systemImage: "point.3.connected.trianglepath.dotted").tag(false)
            Label("Outline", systemImage: "list.bullet.indent").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("Show the map, or the same topics as an outline")
        .disabled(!can(.outline(!isOutline)))
    }
}

/// Puts the map's own find field in the bar.
private struct MapFindFieldHolder: NSViewRepresentable {
    let field: MapFindField

    func makeNSView(context: Context) -> MapFindField { field }

    func updateNSView(_ field: MapFindField, context: Context) {}
}

/// Puts the map's own scroll view in the pane.
private struct MindMapHolder: NSViewRepresentable {
    let view: NSScrollView

    func makeNSView(context: Context) -> NSScrollView { view }

    func updateNSView(_ view: NSScrollView, context: Context) {}
}
