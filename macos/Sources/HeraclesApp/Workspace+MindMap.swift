import AppKit
import HeraclesCore

/// What the menu bar shows of the mind map in the pane with the keyboard:
/// which commands can be chosen, the zoom, the view, the look and the
/// shape the Shape menu ticks.
struct MindMapState: Equatable, Sendable {
    /// The names of the commands that can be performed now.
    var can: Set<String>
    var zoom: CGFloat
    var isOutline: Bool
    var look: MapLookName
    /// The map's shape with nothing or the centre selected, a branch's own
    /// with a branch selected, and `nil` for a branch that takes the map's.
    var shape: MapStructure?
}

/// A map held without keeping it alive: its pane's view owns it.
struct WeakMap {
    weak var map: MindMapController?
}

extension MapCommand {
    /// A name for each command, for the menus to ask about by.
    var name: String {
        switch self {
        case .addChild: "addChild"
        case .addSibling: "addSibling"
        case .addSiblingAbove: "addSiblingAbove"
        case .addParent: "addParent"
        case .editTitle: "editTitle"
        case .delete: "delete"
        case .deleteTopicOnly: "deleteTopicOnly"
        case .selectAll: "selectAll"
        case .duplicate: "duplicate"
        case .copy: "copy"
        case .cut: "cut"
        case .paste: "paste"
        case .undo: "undo"
        case .redo: "redo"
        case .moveUp: "moveUp"
        case .moveDown: "moveDown"
        case .relationship: "relationship"
        case .boundary: "boundary"
        case .summary: "summary"
        case .checkbox: "checkbox"
        case .marker: "marker"
        case .label: "label"
        case .link: "link"
        case .picture: "picture"
        case .note: "note"
        case .color(let color): "color.\(color?.rawValue ?? "none")"
        case .shape(let shape): "shape.\(shape?.rawValue ?? "same")"
        case .look(let look): "look.\(look.rawValue)"
        case .fold: "fold"
        case .foldAll: "foldAll"
        case .unfoldAll: "unfoldAll"
        case .showBranchOnly: "showBranchOnly"
        case .showWholeMap: "showWholeMap"
        case .outline(let on): on ? "outline.on" : "outline.off"
        case .find: "find"
        case .zoomIn: "zoomIn"
        case .zoomOut: "zoomOut"
        case .actualSize: "actualSize"
        case .zoomToFit: "zoomToFit"
        case .exportPDF: "exportPDF"
        case .exportPNG: "exportPNG"
        case .exportOPML: "exportOPML"
        }
    }

    /// Every command there is.
    static let all: [MapCommand] =
        [
            .addChild, .addSibling, .addSiblingAbove, .addParent, .editTitle, .delete, .deleteTopicOnly, .selectAll,
            .duplicate, .copy, .cut, .paste, .undo, .redo, .moveUp, .moveDown, .relationship, .boundary, .summary,
            .checkbox, .marker, .label, .link, .picture, .note, .fold, .foldAll, .unfoldAll, .showBranchOnly,
            .showWholeMap, .outline(true), .outline(false), .find, .zoomIn, .zoomOut, .actualSize, .zoomToFit,
            .exportPDF, .exportPNG, .exportOPML,
        ] + BoardColor.allCases.map { .color($0) } + [.color(nil)]
        + MapStructure.menuOrder.map { .shape($0) } + [.shape(nil)]
        + MapLookName.allCases.map(MapCommand.look)
}

extension MapStructure {
    /// The shapes in the order the Shape menu lists them.
    static let menuOrder: [MapStructure] = [.map, .right, .left, .org, .tree, .timeline, .fishbone]

    /// What the menu and the bar call it.
    var title: String {
        switch self {
        case .map: "Mind Map"
        case .right: "Tree to the Right"
        case .left: "Tree to the Left"
        case .org: "Org Chart"
        case .tree: "List"
        case .timeline: "Timeline"
        case .fishbone: "Fishbone"
        }
    }
}

extension MapLookName {
    var title: String {
        switch self {
        case .classic: "Classic"
        case .boxes: "Boxes"
        case .soft: "Soft"
        case .bold: "Bold"
        case .ink: "Ink"
        }
    }
}

// Mind maps in a window: the menu bar's way to the one with the keyboard.
// Named apart from the whiteboard's, so that a command both have, such as
// `.zoomIn`, never goes to the one not meant without a word.
extension Workspace {
    /// A pane says which map it shows, or with `nil` that it shows none
    /// any longer.
    func registerMap(_ controller: MindMapController?, in leafID: String) {
        if maps[leafID]?.map === controller, controller != nil { return }
        maps[leafID] = controller.map { WeakMap(map: $0) }
    }

    /// The mind map in the pane with the keyboard, when that pane is
    /// showing one.
    var focusedMap: MindMapController? {
        guard activeNote?.kind == .mindMap else { return nil }
        return maps[tree.focusedLeafID]?.map
    }

    /// What the menu bar shows of that map. `nil` when the pane with the
    /// keyboard shows no mind map.
    var mindMapState: MindMapState? {
        guard let map = focusedMap else { return nil }
        let can = Set(MapCommand.all.filter(map.canPerform).map(\.name))
        return MindMapState(can: can, zoom: map.zoom, isOutline: map.isOutline, look: map.document.look,
                            shape: map.currentShape)
    }

    /// Pass a command on to the map with the keyboard. With none, nothing
    /// happens.
    func sendToMap(_ command: MapCommand) {
        switch command {
        // Where to is the window's to ask.
        case .exportPDF: chooseMindMapExportDestination(.pdf)
        case .exportPNG: chooseMindMapExportDestination(.png)
        case .exportOPML: chooseMindMapExportDestination(.opml)
        default: focusedMap?.perform(command)
        }
    }

    /// One of the View menu's zoom items: the map's when a map has the
    /// keyboard, and otherwise the whiteboard's.
    func zoom(_ board: BoardCommand, _ map: MapCommand) {
        if focusedMap != nil { sendToMap(map) } else { send(board) }
    }
}

// A map and a page made of each other. The core does the work, from what
// the library holds; the app first has every view of the note hand over
// what it holds, and then opens what was made, as Make a Page of Its Text
// does for a PDF.
extension Workspace {
    /// Every view of a map closes its open note, ends its typing and saves,
    /// and the one in the pane with the keyboard reads in what the others
    /// handed over: what the library holds is then what was just typed.
    func settleMapViews(of noteID: String) {
        let views = model.editors(MindMapCoordinator.self).filter { $0.shownNoteID == noteID }
        let focused = views.first { $0.map === focusedMap }
        for view in views where view !== focused { view.settle() }
        focused?.catchUp()
        focused?.settle()
    }

    /// Whether a mind map can be made of a note: a page out of the trash.
    func canMakeMindMap(of note: Note?) -> Bool {
        guard let note else { return false }
        return note.kind == .page && !note.trashed
    }

    /// Whether a page can be made of a note: a mind map out of the trash.
    func canMakePage(ofMindMap note: Note?) -> Bool {
        guard let note else { return false }
        return note.kind == .mindMap && !note.trashed
    }

    /// Make a mind map of the page in the focused pane, right after it, and
    /// show it there. What is being typed in the page is saved first.
    @discardableResult
    func makeMindMapOfActivePage() -> Note? {
        guard let note = activeNote, canMakeMindMap(of: note) else { return nil }
        for editor in model.editors(EditorCoordinator.self) where editor.shownNoteID == note.id { editor.save() }
        guard let made = model.attempt({ try model.store.mindMapFromPage(noteId: note.id) }) else { return nil }
        tree.open(made.id)
        return made
    }

    /// Make a page of the mind map in the focused pane, right after it, and
    /// show it there. What is being typed on the map is saved first.
    @discardableResult
    func makePageOfActiveMindMap() -> Note? {
        guard let note = activeNote, canMakePage(ofMindMap: note) else { return nil }
        settleMapViews(of: note.id)
        guard let made = model.attempt({ try model.store.pageFromMindMap(noteId: note.id) }) else { return nil }
        tree.open(made.id)
        return made
    }
}
