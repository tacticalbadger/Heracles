import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// A menu's titles, with a dash for a separator.
private func titles(_ entries: [SidebarMenuEntry]) -> [String] {
    entries.map { $0.isSeparator ? "—" : $0.title }
}

struct SidebarMenuTests {
    private let notebooks = [sidebarNote("nb-1", .notebook), sidebarNote("nb-2", .notebook)]

    private func entries(_ note: Note) -> [SidebarMenuEntry] {
        SidebarMenuEntry.entries(for: note, notebooks: notebooks)
    }

    private func entry(_ title: String, of note: Note) -> SidebarMenuEntry? {
        entries(note).first { $0.title == title }
    }

    @Test func aNotebooksMenu() {
        let menu = entries(notebooks[0])
        #expect(titles(menu) == ["New Page", "New Section", "New To-Do List", "New Whiteboard", "New Mind Map", "—", "Rename…", "Delete Notebook"])
        #expect(menu.map(\.action) == [
            .create(.page, in: "nb-1"), .create(.section, in: "nb-1"), .create(.todoList, in: "nb-1"),
            .create(.whiteboard, in: "nb-1"), .create(.mindMap, in: "nb-1"), nil, .rename("nb-1"), .delete("nb-1"),
        ])
    }

    @Test func aPagesMenuAndASections() {
        let expected = [
            "New Page Inside", "New To-Do List Inside", "New Whiteboard Inside", "New Mind Map Inside", "—", "Rename…", "Duplicate", "Add to Favorites", "Copy Link",
            "Move to Notebook", "—", "Archive", "Move to Trash",
        ]
        #expect(titles(entries(sidebarNote("p", in: "nb-1"))) == expected)
        #expect(titles(entries(sidebarNote("s", .section, in: "nb-1"))) == expected)
        #expect(entries(sidebarNote("p", in: "nb-1")).compactMap(\.action) == [
            .create(.page, in: "p"), .create(.todoList, in: "p"), .create(.whiteboard, in: "p"), .create(.mindMap, in: "p"), .rename("p"),
            .duplicate("p"),
            .setFavorited("p", true),
            .copyLink("p"), .setArchived("p", true), .trash("p"),
        ])
    }

    @Test func nothingIsMadeInsideAToDoListOrTheBoardAndTheBoardIsNotDuplicated() {
        #expect(titles(entries(sidebarNote("l", .todoList, in: "nb-1"))) == [
            "Rename…", "Duplicate", "Add to Favorites", "Copy Link", "Move to Notebook", "—", "Archive", "Move to Trash",
        ])
        #expect(titles(entries(sidebarNote("g", .githubBoard, in: "nb-1"))) == [
            "Rename…", "Add to Favorites", "Copy Link", "Move to Notebook", "—", "Archive", "Move to Trash",
        ])
    }

    @Test func aWhiteboardsMenuOffersNothingInside() {
        #expect(titles(entries(sidebarNote("w", .whiteboard, in: "nb-1"))) == [
            "Rename…", "Duplicate", "Add to Favorites", "Copy Link", "Move to Notebook", "—", "Archive", "Move to Trash",
        ])
    }

    @Test func aPDFsMenuOffersNothingInside() {
        #expect(titles(entries(sidebarNote("f", .pdf, in: "nb-1"))) == [
            "Rename…", "Duplicate", "Add to Favorites", "Copy Link", "Move to Notebook", "—", "Archive", "Move to Trash",
        ])
    }

    @Test func aFavoriteAndAnArchivedNoteAreOfferedTheWayBack() {
        let favorite = sidebarNote("p", in: "nb-1", favorited: true)
        #expect(entry("Remove from Favorites", of: favorite)?.action == .setFavorited("p", false))
        #expect(entry("Add to Favorites", of: favorite) == nil)
        let archived = sidebarNote("p", in: "nb-1", archived: true)
        #expect(entry("Unarchive", of: archived)?.action == .setArchived("p", false))
    }

    @Test func moveToNotebookListsTheNotebooks() {
        let move = entry("Move to Notebook", of: sidebarNote("p", in: "nb-1"))
        #expect(move?.action == nil)
        #expect(move?.children.map(\.title) == ["nb-1", "nb-2"])
        #expect(move?.children.map(\.action) == [.move("p", toNotebook: "nb-1"), .move("p", toNotebook: "nb-2")])
    }

    @Test func whatIsInTheTrashCanBePutBackOrDeleted() {
        for note in [sidebarNote("p", in: "nb-1", trashed: true), sidebarNote("nb-9", .notebook, trashed: true)] {
            let menu = entries(note)
            #expect(titles(menu) == ["Put Back", "Delete Permanently", "—", "Empty Trash"])
            #expect(menu.map(\.action) == [.restore(note.id), .delete(note.id), nil, .emptyTrash])
        }
    }

    @Test func whatCannotBeUndoneIsMarked() {
        let marked = [notebooks[0], sidebarNote("p", in: "nb-1"), sidebarNote("t", in: "nb-1", trashed: true)]
            .flatMap(entries).filter(\.isDestructive).map(\.title)
        #expect(marked == ["Delete Notebook", "Move to Trash", "Delete Permanently", "Empty Trash"])
    }
}

/// What the entries do, against a real core in a throwaway folder.
@MainActor
struct SidebarActionsTests {
    let model: AppModel
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("heracles-sidebar-tests-\(UUID().uuidString)"))
    private let chosen = Chosen()

    /// What the window is told: which note to show, and which to rename.
    @MainActor
    private final class Chosen {
        var selection: String?
        var renaming: [String] = []
    }

    init() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("heracles-sidebar-tests-\(UUID().uuidString)")
        model = try AppModel(store: try Store(dataDir: directory.path))
    }

    private var notebook: Note { model.library.notebooks[0].note }

    private var actions: SidebarActions {
        let chosen = chosen
        return SidebarActions(
            model: model, selection: { chosen.selection }, select: { chosen.selection = $0 },
            rename: { chosen.renaming.append($0.id) }, pasteboard: pasteboard)
    }

    @Test func aNoteThatIsMadeOrCopiedIsShown() throws {
        actions.perform(.create(.page, in: notebook.id))
        let page = try #require(model.library.notebooks[0].children.first?.note)
        #expect(chosen.selection == page.id)
        actions.perform(.duplicate(page.id))
        #expect(model.library.notebooks[0].children.count == 2)
        #expect(chosen.selection != page.id)
    }

    @Test func aNoteThatIsDeletedIsLetGoOf() throws {
        let page = try #require(model.createNote(.page, in: notebook.id))
        let other = try #require(model.createNote(.page, in: notebook.id))
        chosen.selection = page.id
        actions.perform(.trash(other.id))
        actions.perform(.emptyTrash)
        #expect(chosen.selection == page.id)
        actions.perform(.trash(page.id))
        actions.perform(.delete(page.id))
        #expect(chosen.selection == nil)
        #expect(model.library.note(page.id) == nil)
    }

    @Test func theRestGoToTheModel() throws {
        let page = try #require(model.createNote(.page, in: notebook.id))
        let second = try #require(model.createNote(.notebook, in: nil, title: "Second"))
        actions.perform(.setFavorited(page.id, true))
        #expect(model.library.favorites.map(\.id) == [page.id])
        actions.perform(.move(page.id, toNotebook: second.id))
        #expect(model.library.note(page.id)?.parentId == second.id)
        actions.perform(.setArchived(page.id, true))
        #expect(model.library.archived.map(\.id) == [page.id])
        actions.perform(.setArchived(page.id, false))
        actions.perform(.trash(page.id))
        #expect(model.library.trashed.map(\.id) == [page.id])
        actions.perform(.restore(page.id))
        #expect(model.library.trashed.isEmpty)
        actions.perform(.rename(page.id))
        #expect(chosen.renaming == [page.id])
        actions.perform(.copyLink(page.id))
        #expect(pasteboard.string(forType: .string) == AppLink(noteID: page.id, blockID: nil).url.absoluteString)
    }
}
