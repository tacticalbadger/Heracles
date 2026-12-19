import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// An outline view that remembers where it was last told to show a drop,
/// which AppKit keeps to itself.
final class RecordingOutlineView: NSOutlineView {
    var shownDrop: (item: Any?, index: Int)?

    override func setDropItem(_ item: Any?, dropChildIndex index: Int) {
        shownDrop = (item, index)
        super.setDropItem(item, dropChildIndex: index)
    }
}

/// Stands in for a drag in progress. All a drop is asked about is what is
/// on its pasteboard, and for some where in the window the pointer is.
final class DragStandIn: NSObject, NSDraggingInfo {
    let pasteboard: NSPasteboard

    init(_ pasteboard: NSPasteboard) {
        self.pasteboard = pasteboard
    }

    /// A drag carrying this, under this type.
    convenience init(_ string: String, as type: NSPasteboard.PasteboardType) {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("heracles-drag-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString(string, forType: type)
        self.init(pasteboard)
    }

    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .move }
    var draggingLocation: NSPoint = .zero
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pasteboard }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(
        options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
        using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
}

/// The sidebar's outline view in a window nobody sees, on a real model with
/// a real core behind it in a throwaway folder.
///
/// The library it starts with: one notebook, NB, holding the section Travel
/// with the pages Alpha, Beta and Gamma in it, and the to-do list Chores.
@MainActor
final class SidebarHarness {
    let model: AppModel
    let outline = RecordingOutlineView()
    let controller: SidebarOutlineController
    let window: NSWindow
    var chosen: [String] = []
    let travel: Note
    let alpha: Note
    let beta: Note
    let gamma: Note
    let chores: Note

    init() throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("heracles-sidebar-outline-\(UUID().uuidString)")
        let model = try AppModel(store: try Store(dataDir: directory.path))
        self.model = model
        controller = SidebarOutlineController(outlineView: outline)
        let notebook = model.library.notebooks[0].note
        model.rename(notebook.id, to: "NB")
        func make(_ kind: NoteKind, _ title: String, in parent: Note) throws -> Note {
            try #require(model.createNote(kind, in: parent.id, title: title))
        }
        travel = try make(.section, "Travel", in: notebook)
        alpha = try make(.page, "Alpha", in: travel)
        beta = try make(.page, "Beta", in: travel)
        gamma = try make(.page, "Gamma", in: travel)
        chores = try make(.todoList, "Chores", in: notebook)

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = controller.scrollView
        controller.choose = { [unowned self] id in self.chosen.append(id) }
        controller.move = { [unowned model] id, parent, before in model.move(id, to: parent, before: before) }
    }

    var notebook: Note { model.library.notebooks[0].note }

    func make(_ title: String, _ kind: NoteKind = .page, in parent: Note) throws -> Note {
        try #require(model.createNote(kind, in: parent.id, title: title))
    }

    /// Show the library as it is now.
    func show(selected: String? = nil) {
        controller.show(model.library, selected: selected)
        window.layoutIfNeeded()
    }

    /// A row's id as a name a test can read: `tree:Alpha`, `heading:favorites`.
    func name(_ rowID: String) -> String {
        let parts = rowID.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0] != "heading", let note = model.library.note(parts[1]) else { return rowID }
        return "\(parts[0]):\(note.title)"
    }

    /// The rows showing, top to bottom.
    var shown: [String] { controller.shownRowIDs.map(name) }

    var selected: String? { controller.selectedRowID.map(name) }

    /// The tree under the notebooks as the library has it: "NB[Travel[Alpha Beta] Chores]".
    var tree: String {
        func write(_ nodes: [LibraryNode]) -> String {
            nodes.map { $0.children.isEmpty ? $0.note.title : "\($0.note.title)[\(write($0.children))]" }.joined(separator: " ")
        }
        return write(model.library.notebooks)
    }

    func item(_ place: SidebarRow.Place, _ note: Note) throws -> SidebarItem {
        try #require(controller.item(for: "\(place.rawValue):\(note.id)"))
    }

    /// What a row shows as its title.
    func title(of place: SidebarRow.Place, _ note: Note) throws -> String? {
        let row = controller.outlineView.row(forItem: try item(place, note))
        let cell = controller.outlineView.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView
        return cell?.textField?.stringValue
    }

    /// Pick a row up: the drag that carries what the row puts on the
    /// pasteboard, or `nil` when the row cannot be picked up.
    func pickUp(_ item: SidebarItem) -> DragStandIn? {
        guard let writer = controller.outlineView(outline, pasteboardWriterForItem: item) else { return nil }
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("heracles-drag-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects([writer])
        return DragStandIn(pasteboard)
    }

    /// Hold a drag over a place and let go, as AppKit does it: ask whether
    /// it may land, then hand the drop over at the place the answer said
    /// to show it. Then show the library as it is afterwards.
    @discardableResult
    func drop(_ drag: DragStandIn, on target: SidebarItem?, at index: Int = NSOutlineViewDropOnItemIndex) -> (offered: NSDragOperation, taken: Bool) {
        outline.shownDrop = nil
        let offered = controller.outlineView(outline, validateDrop: drag, proposedItem: target, proposedChildIndex: index)
        let place = offered == [] ? (item: target as Any?, index: index) : outline.shownDrop ?? (target, index)
        let taken = controller.outlineView(outline, acceptDrop: drag, item: place.item, childIndex: place.index)
        show(selected: controller.selectedRowID.flatMap { $0.split(separator: ":", maxSplits: 1).last.map(String.init) })
        return (offered, taken)
    }

    /// Select a row the way a click does.
    func click(_ place: SidebarRow.Place, _ note: Note) throws {
        let row = controller.outlineView.row(forItem: try item(place, note))
        controller.outlineView.selectRowIndexes([row], byExtendingSelection: false)
    }
}

@MainActor
struct SidebarOutlineTests {
    @Test func itListsTheSectionsWithHeadingsOpenAndNotesClosed() throws {
        let harness = try SidebarHarness()
        let old = try harness.make("Old", in: harness.notebook)
        let gone = try harness.make("Gone", in: harness.notebook)
        harness.model.setFavorited(harness.alpha.id, true)
        harness.model.setArchived(old.id, true)
        harness.model.trash(gone.id)
        harness.show()
        #expect(harness.shown == [
            "heading:favorites", "favorites:Alpha", "tree:NB", "tree:Travel", "tree:Chores", "heading:archive", "archive:Old",
            "heading:trash", "trash:Gone",
        ])
        harness.controller.open("tree:\(harness.travel.id)")
        #expect(harness.shown.dropFirst(3).prefix(4) == ["tree:Travel", "tree:Alpha", "tree:Beta", "tree:Gamma"])
        #expect(try harness.title(of: .tree, harness.alpha) == "Alpha")
        #expect(try harness.title(of: .tree, harness.notebook) == "NB")
        // A list that fits shows no scroll bar.
        #expect(harness.controller.scrollView.autohidesScrollers)
    }

    @Test func whatIsOpenAndSelectedStaysSoWhenTheLibraryChanges() throws {
        let harness = try SidebarHarness()
        harness.show()
        harness.controller.open("tree:\(harness.travel.id)")
        harness.show(selected: harness.beta.id)
        #expect(harness.selected == "tree:Beta")
        // A change made anywhere: here, another window renaming a page.
        harness.model.rename(harness.alpha.id, to: "Renamed")
        harness.show(selected: harness.beta.id)
        #expect(harness.shown == ["tree:NB", "tree:Travel", "tree:Renamed", "tree:Beta", "tree:Gamma", "tree:Chores"])
        #expect(try harness.title(of: .tree, harness.alpha) == "Renamed")
        #expect(harness.selected == "tree:Beta")
        #expect(harness.chosen.isEmpty)
    }

    @Test func theSelectedNotesRowIsItsRowInTheTreeAndInFavoritesWhenThatIsHidden() throws {
        let harness = try SidebarHarness()
        harness.model.setFavorited(harness.alpha.id, true)
        // Travel is closed, so Alpha shows only under Favorites.
        harness.show(selected: harness.alpha.id)
        #expect(harness.selected == "favorites:Alpha")
        harness.show(selected: harness.chores.id)
        harness.controller.open("tree:\(harness.travel.id)")
        harness.show(selected: harness.alpha.id)
        #expect(harness.selected == "tree:Alpha")
        // A note that is nowhere in sight selects nothing.
        harness.show(selected: "no-such-note")
        #expect(harness.selected == nil)
    }

    @Test func choosingARowTellsTheAppAndBeingShownOneDoesNot() throws {
        let harness = try SidebarHarness()
        harness.show(selected: harness.chores.id)
        #expect(harness.chosen.isEmpty)
        try harness.click(.tree, harness.travel)
        #expect(harness.chosen == [harness.travel.id])
        // The app answers by showing that note, which is not a second choice.
        harness.show(selected: harness.travel.id)
        #expect(harness.chosen == [harness.travel.id])
        #expect(harness.selected == "tree:Travel")
    }

    @Test func aClickOnAFavoriteStaysOnTheFavorite() throws {
        let harness = try SidebarHarness()
        harness.model.setFavorited(harness.alpha.id, true)
        harness.show()
        harness.controller.open("tree:\(harness.travel.id)")
        try harness.click(.favorites, harness.alpha)
        harness.show(selected: harness.alpha.id)
        #expect(harness.selected == "favorites:Alpha")
    }

    @Test func closingARowOverTheSelectedNoteOpensNothing() throws {
        let harness = try SidebarHarness()
        harness.show()
        harness.controller.open("tree:\(harness.travel.id)")
        harness.show(selected: harness.alpha.id)
        #expect(harness.selected == "tree:Alpha")
        // As a click on the arrow beside Travel. The outline view moves its
        // selection to the row that closed, which nobody chose.
        harness.outline.collapseItem(try harness.item(.tree, harness.travel))
        #expect(harness.chosen.isEmpty)
        // The note in the pane is out of sight, so no row is selected.
        #expect(harness.selected == nil)
        harness.outline.expandItem(try harness.item(.tree, harness.travel))
        #expect(harness.selected == "tree:Alpha")
        #expect(harness.chosen.isEmpty)
    }

    @Test func aHeadingsRowAndANotesRowAreNotMadeFromEachOther() throws {
        let harness = try SidebarHarness()
        harness.show()
        func kind(_ note: Note) throws -> NSUserInterfaceItemIdentifier? {
            let row = harness.outline.row(forItem: try harness.item(.tree, note))
            return harness.outline.view(atColumn: 0, row: row, makeIfNecessary: true)?.identifier
        }
        // The outline view dresses a heading's row its own way, and a row
        // handed on from one to the other would keep the wrong dress.
        #expect(try kind(harness.notebook) != nil)
        #expect(try kind(harness.notebook) != (try kind(harness.travel)))
        #expect(try kind(harness.travel) == (try kind(harness.chores)))
    }

    @Test func headingsAreHeadingRowsAndCannotBeSelected() throws {
        let harness = try SidebarHarness()
        harness.model.setFavorited(harness.alpha.id, true)
        harness.show()
        let outline = harness.controller.outlineView
        let favorites = try #require(harness.controller.item(for: "heading:favorites"))
        let notebook = try harness.item(.tree, harness.notebook)
        let section = try harness.item(.tree, harness.travel)
        #expect(harness.controller.outlineView(outline, isGroupItem: favorites))
        #expect(harness.controller.outlineView(outline, isGroupItem: notebook))
        #expect(!harness.controller.outlineView(outline, isGroupItem: section))
        #expect(!harness.controller.outlineView(outline, shouldSelectItem: favorites))
        #expect(!harness.controller.outlineView(outline, shouldSelectItem: notebook))
        #expect(harness.controller.outlineView(outline, shouldSelectItem: section))
    }
}

@MainActor
struct SidebarOutlineMenuTests {
    /// A menu's titles, with a dash for a separator.
    private func titles(_ menu: NSMenu) -> [String] {
        menu.items.map { $0.isSeparatorItem ? "—" : $0.title }
    }

    @Test func aRowsMenuIsBuiltFromItsEntries() throws {
        let harness = try SidebarHarness()
        harness.model.setFavorited(harness.alpha.id, true)
        let notebooks = [harness.notebook]
        var done: [SidebarAction] = []
        harness.controller.menuEntries = { SidebarMenuEntry.entries(for: $0, notebooks: notebooks) }
        harness.controller.perform = { done.append($0) }
        harness.show()

        let menu = try #require(harness.controller.menu(for: try harness.item(.tree, harness.travel)))
        #expect(titles(menu) == [
            "New Page Inside", "New To-Do List Inside", "New Whiteboard Inside", "New Mind Map Inside", "—", "Rename…", "Duplicate", "Add to Favorites",
            "Copy Link", "Move to Notebook", "—", "Archive", "Move to Trash",
        ])
        // The notebooks to move to are a menu of their own.
        let move = try #require(menu.items.first { $0.title == "Move to Notebook" })
        #expect(move.submenu.map(titles) == ["NB"])
        // Choosing an item does what its entry says.
        func take(_ item: NSMenuItem) { _ = item.target?.perform(item.action, with: item) }
        take(try #require(menu.items.first { $0.title == "Move to Trash" }))
        take(try #require(move.submenu?.items.first))
        #expect(done == [.trash(harness.travel.id), .move(harness.travel.id, toNotebook: harness.notebook.id)])

        // A notebook's heading has the notebook's menu, and a heading that is no note has none.
        let heading = try #require(harness.controller.menu(for: try harness.item(.tree, harness.notebook)))
        #expect(titles(heading).first == "New Page")
        #expect(harness.controller.menu(for: try #require(harness.controller.item(for: "heading:favorites"))) == nil)
    }

    @Test func theOutlineViewAsksForItsMenuWhenARowIsRightClicked() throws {
        let harness = try SidebarHarness()
        harness.show()
        // AppKit fills the outline view's own menu for the row under the click.
        let menu = try #require(harness.outline.menu)
        #expect(menu.delegate === harness.controller)
    }
}

/// Dragging, through the three calls AppKit makes of the outline view's
/// data source: what a row puts on the pasteboard, whether a drop may
/// land, and the drop itself.
@MainActor
struct SidebarDraggingTests {
    // MARK: Files

    /// A drag of files, as one out of the Finder.
    private func drag(files: [URL]) -> DragStandIn {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("heracles-drag-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects(files.map { $0 as NSURL })
        return DragStandIn(pasteboard)
    }

    /// Files in a folder of the test's own, each with a line in it.
    private func files(_ names: [String]) throws -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-sidebar-files-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try names.map { name in
            let file = folder.appendingPathComponent(name)
            if name.hasSuffix("/") {
                try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
            } else {
                try "a,b\n".write(to: file, atomically: true, encoding: .utf8)
            }
            return file
        }
    }

    @Test func aFileHeldOverTheSidebarIsACopyAndTheLineShowsWhereItLands() throws {
        let harness = try SidebarHarness()
        harness.show()
        var asked: [(files: [URL], parent: String?, before: String?)] = []
        harness.controller.importFiles = { asked.append(($0, $1, $2)) }
        let dragged = try files(["Kit.csv"])
        let section = try harness.item(.tree, harness.travel)
        harness.controller.open(section.row.id)

        // Between Alpha and Beta.
        let result = harness.drop(drag(files: dragged), on: section, at: 1)

        #expect(result.offered == .copy)
        #expect(result.taken)
        #expect(asked.count == 1)
        #expect(asked.first?.files == dragged)
        #expect(asked.first?.parent == harness.travel.id)
        #expect(asked.first?.before == harness.beta.id)
    }

    @Test func aFileLetGoOnASectionIsImportedIntoItAndTheSectionOpens() throws {
        let harness = try SidebarHarness()
        harness.show()
        var asked: [(files: [URL], parent: String?, before: String?)] = []
        harness.controller.importFiles = { asked.append(($0, $1, $2)) }
        let dragged = try files(["Report.docx", "Sums.XLSX"])
        let section = try harness.item(.tree, harness.travel)
        #expect(!harness.outline.isItemExpanded(section))

        let result = harness.drop(drag(files: dragged), on: section)

        #expect(result.offered == .copy && result.taken)
        #expect(asked.first?.files == dragged, "in the order the drag gives them")
        #expect(asked.first?.parent == harness.travel.id)
        #expect(asked.first?.before == nil)
        #expect(harness.outline.isItemExpanded(try harness.item(.tree, harness.travel)), "what it lands in is opened")
    }

    @Test func aFileLetGoOnAToDoListLandsBesideIt() throws {
        let harness = try SidebarHarness()
        harness.show()
        var asked: [(files: [URL], parent: String?, before: String?)] = []
        harness.controller.importFiles = { asked.append(($0, $1, $2)) }

        let result = harness.drop(drag(files: try files(["Kit.csv"])), on: try harness.item(.tree, harness.chores))

        #expect(result.offered == .copy && result.taken)
        #expect(asked.first?.parent == harness.notebook.id)
    }

    @Test func filesTheCoreDoesNotReadAndFoldersAreNotTaken() throws {
        let harness = try SidebarHarness()
        harness.show()
        var asked = 0
        harness.controller.importFiles = { _, _, _ in asked += 1 }
        let section = try harness.item(.tree, harness.travel)

        let refused = harness.drop(drag(files: try files(["Archive.zip", "Folder.csv/", "Movie.mov"])), on: section)
        #expect(refused.offered == [] && !refused.taken)
        #expect(asked == 0)

        // Among files it reads and files it does not, it takes the ones it reads.
        var taken: [URL] = []
        harness.controller.importFiles = { files, _, _ in taken = files }
        let mixed = try files(["Archive.zip", "Kit.csv"])
        let some = harness.drop(drag(files: mixed), on: section)
        #expect(some.offered == .copy && some.taken)
        #expect(taken == [mixed[1]])
    }

    @Test func aNoteMayBeCopiedToAnotherViewOfTheAppAndIsStillMovedHere() throws {
        // A whiteboard takes a note dragged from the sidebar, as a link to
        // it: a copy, since the note stays where it is.
        // In the sidebar itself a note is still moved: the tests of that
        // are the ones above, and they pass unchanged.
        #expect(SidebarOutlineController.dragOperations == [.move, .copy])
    }

    @Test func aDragOfFilesAndADragOfANoteDoNotMeet() throws {
        let harness = try SidebarHarness()
        harness.show()
        var imports = 0
        var moves = 0
        harness.controller.importFiles = { _, _, _ in imports += 1 }
        let move = harness.controller.move
        harness.controller.move = { id, parent, before in
            moves += 1
            move(id, parent, before)
        }
        let section = try harness.item(.tree, harness.travel)
        harness.controller.open(section.row.id)

        // A note's drag still moves it, and imports nothing.
        let note = harness.drop(DragStandIn(harness.gamma.id, as: .sidebarNote), on: section, at: 0)
        #expect(note.offered == .move && note.taken)
        #expect(moves == 1 && imports == 0)
        // A file's drag never moves a note.
        harness.drop(drag(files: try files(["Kit.csv"])), on: try harness.item(.tree, harness.travel))
        #expect(moves == 1 && imports == 1)
        // Nor does a file dropped where nothing may land do anything.
        let nowhere = harness.drop(drag(files: try files(["Kit.csv"])), on: nil)
        #expect(nowhere.offered == [] && !nowhere.taken)
        #expect(imports == 1)
    }

    @Test func aPageDraggedBetweenTwoOthersLandsThere() throws {
        let harness = try SidebarHarness()
        harness.show()
        harness.controller.open("tree:\(harness.travel.id)")
        let drag = try #require(harness.pickUp(try harness.item(.tree, harness.gamma)))
        let result = harness.drop(drag, on: try harness.item(.tree, harness.travel), at: 1)
        #expect(result.offered == .move)
        #expect(result.taken)
        #expect(harness.tree == "NB[Travel[Alpha Gamma Beta] Chores]")
        #expect(harness.shown == ["tree:NB", "tree:Travel", "tree:Alpha", "tree:Gamma", "tree:Beta", "tree:Chores"])
    }

    @Test func movedDownAmongItsNeighboursItLandsWhereItWasLetGo() throws {
        let harness = try SidebarHarness()
        harness.show()
        harness.controller.open("tree:\(harness.travel.id)")
        let drag = try #require(harness.pickUp(try harness.item(.tree, harness.alpha)))
        harness.drop(drag, on: try harness.item(.tree, harness.travel), at: 2)
        #expect(harness.tree == "NB[Travel[Beta Alpha Gamma] Chores]")
    }

    @Test func aPageDroppedOnAClosedSectionGoesInsideAndTheSectionOpens() throws {
        let harness = try SidebarHarness()
        let loose = try harness.make("Loose", in: harness.notebook)
        harness.show()
        #expect(harness.shown == ["tree:NB", "tree:Travel", "tree:Chores", "tree:Loose"])
        let drag = try #require(harness.pickUp(try harness.item(.tree, loose)))
        #expect(harness.drop(drag, on: try harness.item(.tree, harness.travel)).taken)
        #expect(harness.tree == "NB[Travel[Alpha Beta Gamma Loose] Chores]")
        #expect(harness.shown == ["tree:NB", "tree:Travel", "tree:Alpha", "tree:Beta", "tree:Gamma", "tree:Loose", "tree:Chores"])
    }

    @Test func aNotebookIsMovedAmongNotebooks() throws {
        let harness = try SidebarHarness()
        let second = try #require(harness.model.createNote(.notebook, in: nil, title: "Second"))
        harness.show()
        #expect(harness.tree == "NB[Travel[Alpha Beta Gamma] Chores] Second")
        let drag = try #require(harness.pickUp(try harness.item(.tree, second)))
        #expect(harness.drop(drag, on: nil, at: 0).taken)
        #expect(harness.tree == "Second NB[Travel[Alpha Beta Gamma] Chores]")
        // And a heading's row can be picked up in the first place.
        let row = harness.outline.row(forItem: try harness.item(.tree, second))
        #expect(harness.outline.canDragRows(with: [row], at: .zero))
    }

    @Test func aFavoritesRowMovesTheNoteItself() throws {
        let harness = try SidebarHarness()
        harness.model.setFavorited(harness.alpha.id, true)
        harness.show()
        let drag = try #require(harness.pickUp(try harness.item(.favorites, harness.alpha)))
        #expect(harness.drop(drag, on: try harness.item(.tree, harness.notebook)).taken)
        #expect(harness.tree == "NB[Travel[Beta Gamma] Chores Alpha]")
    }

    @Test func aDropOnAToDoListIsShownAndLandsAfterIt() throws {
        let harness = try SidebarHarness()
        harness.show()
        harness.controller.open("tree:\(harness.travel.id)")
        let drag = try #require(harness.pickUp(try harness.item(.tree, harness.alpha)))
        let result = harness.drop(drag, on: try harness.item(.tree, harness.chores))
        #expect(result.offered == .move)
        // The line is drawn where the note will go, not on the list.
        #expect(harness.outline.shownDrop?.item as? SidebarItem === (try harness.item(.tree, harness.notebook)))
        #expect(harness.outline.shownDrop?.index == 2)
        #expect(harness.tree == "NB[Travel[Beta Gamma] Chores Alpha]")
    }

    @Test func belowEverythingANoteGoesToTheEndOfTheLastNotebook() throws {
        let harness = try SidebarHarness()
        harness.show()
        harness.controller.open("tree:\(harness.travel.id)")
        let drag = try #require(harness.pickUp(try harness.item(.tree, harness.alpha)))
        #expect(harness.drop(drag, on: nil).taken)
        #expect(harness.tree == "NB[Travel[Beta Gamma] Chores Alpha]")
    }

    @Test func whatCannotBeIsRefused() throws {
        let harness = try SidebarHarness()
        let old = try harness.make("Old", in: harness.notebook)
        let gone = try harness.make("Gone", in: harness.notebook)
        harness.model.setFavorited(harness.beta.id, true)
        harness.model.setArchived(old.id, true)
        harness.model.trash(gone.id)
        harness.show()
        harness.controller.open("tree:\(harness.travel.id)")
        let before = harness.tree
        func refused(_ drag: DragStandIn, on target: SidebarItem?, at index: Int = NSOutlineViewDropOnItemIndex) -> Bool {
            let result = harness.drop(drag, on: target, at: index)
            return result.offered == [] && !result.taken
        }

        // Inside itself, or inside what is under it.
        let section = try #require(harness.pickUp(try harness.item(.tree, harness.travel)))
        #expect(refused(section, on: try harness.item(.tree, harness.travel)))
        #expect(refused(section, on: try harness.item(.tree, harness.alpha)))
        // Into Favorites, Archive or Trash.
        let page = try #require(harness.pickUp(try harness.item(.tree, harness.alpha)))
        let favorites = try #require(harness.controller.item(for: "heading:favorites"))
        let archive = try #require(harness.controller.item(for: "heading:archive"))
        #expect(refused(page, on: favorites, at: 0))
        #expect(refused(page, on: try harness.item(.favorites, harness.beta)))
        #expect(refused(page, on: archive))
        #expect(refused(page, on: try harness.item(.trash, gone)))
        // What is not a note of this library.
        #expect(refused(DragStandIn("no-such-note", as: .sidebarNote), on: try harness.item(.tree, harness.notebook)))
        #expect(refused(DragStandIn(harness.alpha.id, as: .string), on: try harness.item(.tree, harness.notebook)))
        #expect(harness.tree == before)

        // And these cannot be picked up at all.
        #expect(harness.pickUp(try #require(harness.controller.item(for: "heading:favorites"))) == nil)
        #expect(harness.pickUp(try harness.item(.archive, old)) == nil)
        #expect(harness.pickUp(try harness.item(.trash, gone)) == nil)
    }

    @Test func aDragIsCarriedUnderANameOfItsOwnAndNothingElse() throws {
        let harness = try SidebarHarness()
        harness.show()
        let drag = try #require(harness.pickUp(try harness.item(.tree, harness.travel)))
        #expect(drag.pasteboard.string(forType: .sidebarNote) == harness.travel.id)
        // Not as text: dropped on a text field, it types nothing.
        #expect(drag.pasteboard.string(forType: .string) == nil)
        #expect(NSPasteboard.PasteboardType.sidebarNote.rawValue == "com.heracles.notes.sidebar-note")
        // Beside its own notes, the sidebar takes files, which it imports.
        #expect(Set(harness.outline.registeredDraggedTypes) == [.sidebarNote, .fileURL])
        // A drop is shown the way a sidebar shows one: the row it goes in lit, or a line between two.
        #expect(harness.outline.draggingDestinationFeedbackStyle == .sourceList)
    }
}

/// The search field over the sidebar. The sidebar's list is not a SwiftUI
/// list any more, so the field SwiftUI used to put above one is the app's own.
@MainActor
struct SidebarSearchTests {
    @MainActor
    private final class Heard {
        var texts: [String] = []
    }

    @Test func whatIsTypedIsHandedOnAsItIsTyped() {
        let heard = Heard()
        let search = SidebarSearchController(placeholder: "Search notes") { heard.texts.append($0) }
        #expect(search.field.placeholderString == "Search notes")
        search.field.stringValue = "fer"
        search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: search.field))
        #expect(heard.texts == ["fer"])
        // The field's own button empties it and sends its action.
        search.field.stringValue = ""
        _ = search.field.target?.perform(search.field.action, with: search.field)
        #expect(heard.texts == ["fer", ""])
    }

    @Test func theFieldTakesTheKeyboardWhenAskedAndNotByItself() throws {
        let search = SidebarSearchController(placeholder: "Search notes") { _ in }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        search.field.frame = NSRect(x: 10, y: 40, width: 240, height: 22)
        window.contentView?.addSubview(search.field)
        // A window that opens hands the keyboard to its first field. The
        // search field declines: nobody asked to search.
        window.makeFirstResponder(search.field)
        #expect(window.firstResponder === window)
        #expect(search.field.currentEditor() == nil)
        // A click in it, or a key that moves to it, is asking.
        let click = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: NSPoint(x: 20, y: 50), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        search.field.currentEvent = { click }
        window.makeFirstResponder(search.field)
        #expect(search.field.currentEditor() != nil)
    }

    @Test func textSetFromOutsideIsShownAndNotHandedBack() {
        let heard = Heard()
        let search = SidebarSearchController(placeholder: "Search notes") { heard.texts.append($0) }
        search.show("ferry")
        #expect(search.field.stringValue == "ferry")
        #expect(heard.texts.isEmpty)
    }
}
