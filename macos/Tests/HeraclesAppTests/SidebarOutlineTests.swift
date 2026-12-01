import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// The sidebar's outline view in a window nobody sees, on a real model with
/// a real core behind it in a throwaway folder.
///
/// The library it starts with: one notebook, NB, holding the section Travel
/// with the pages Alpha, Beta and Gamma in it, and the to-do list Chores.
@MainActor
final class SidebarHarness {
    let model: AppModel
    let controller = SidebarOutlineController()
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
