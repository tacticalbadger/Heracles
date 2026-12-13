import HeraclesCore
import Testing

@testable import HeraclesApp

func sidebarNote(
    _ id: String, _ kind: NoteKind = .page, in parent: String? = nil, at position: Int64 = 0,
    favorited: Bool = false, archived: Bool = false, trashed: Bool = false
) -> Note {
    Note(
        id: id, kind: kind, parentId: parent, title: id, icon: nil, position: position,
        favorited: favorited, archived: archived, trashed: trashed,
        createdAt: "2026-01-01T00:00:00.000Z", updatedAt: "2026-01-01T00:00:00.000Z")
}

/// Two notebooks with one of everything in the first. With `extras`, a
/// favorite, an archived page and a trashed one as well.
func sidebarLibrary(extras: Bool = true) -> Library {
    var notes = [
        sidebarNote("nb-1", .notebook, at: 0),
        sidebarNote("nb-2", .notebook, at: 1),
        sidebarNote("section", .section, in: "nb-1", at: 0),
        sidebarNote("page-a", in: "section", at: 0, favorited: extras),
        sidebarNote("page-b", in: "section", at: 1),
        sidebarNote("page-c", in: "section", at: 2),
        sidebarNote("child", in: "page-a", at: 0),
        sidebarNote("list", .todoList, in: "nb-1", at: 1),
        sidebarNote("board", .githubBoard, in: "nb-1", at: 2),
        sidebarNote("loose", in: "nb-2", at: 0),
    ]
    if extras {
        notes += [
            sidebarNote("old", in: "nb-1", at: 3, archived: true),
            sidebarNote("gone", in: "nb-1", at: 4, trashed: true),
        ]
    }
    return Library(notes: notes)
}

/// Rows written as nested lists of what they show: "a[b[c] d]".
func outline(_ rows: [SidebarRow]) -> String {
    rows.map { row in
        let name = row.note?.id ?? row.title
        return row.children.isEmpty ? name : "\(name)[\(outline(row.children))]"
    }.joined(separator: " ")
}

/// Every row, the ones inside others included, top to bottom.
func flattened(_ rows: [SidebarRow]) -> [SidebarRow] {
    rows.flatMap { [$0] + flattened($0.children) }
}

struct SidebarRowsTests {
    @Test func aWhiteboardHoldsNoNotes() {
        #expect(!NoteKind.whiteboard.holdsNotes)
        #expect(sidebarNote("w", .whiteboard, in: "nb-1").symbol == "rectangle.3.group")
    }

    @Test func aPDFHoldsNoNotes() {
        #expect(!NoteKind.pdf.holdsNotes)
        #expect(sidebarNote("f", .pdf, in: "nb-1").symbol == "doc.richtext")
    }

    @Test func theSectionsComeInOrderAndOnlyWhenTheyHoldSomething() {
        #expect(SidebarRow.rows(for: sidebarLibrary()).map(\.title) == ["Favorites", "nb-1", "nb-2", "Archive", "Trash"])
        #expect(SidebarRow.rows(for: sidebarLibrary(extras: false)).map(\.title) == ["nb-1", "nb-2"])
    }

    @Test func aNotebooksRowsAreItsTree() {
        let rows = SidebarRow.rows(for: sidebarLibrary())
        #expect(outline(rows) == "Favorites[page-a] nb-1[section[page-a[child] page-b page-c] list board] nb-2[loose] Archive[old] Trash[gone]")
    }

    @Test func aFavoriteIsListedTwiceUnderTwoIds() {
        let rows = flattened(SidebarRow.rows(for: sidebarLibrary()))
        #expect(rows.filter { $0.note?.id == "page-a" }.map(\.id) == ["favorites:page-a", "tree:page-a"])
        // In Favorites it is a row by itself: what is under it shows in the tree.
        #expect(rows.first { $0.id == "favorites:page-a" }?.children.isEmpty == true)
    }

    @Test func everyRowSaysWhichSectionItIsIn() {
        let rows = flattened(SidebarRow.rows(for: sidebarLibrary()))
        #expect(rows.first { $0.id == "archive:old" }?.place == .archive)
        #expect(rows.first { $0.id == "trash:gone" }?.place == .trash)
        #expect(rows.first { $0.id == "tree:child" }?.place == .tree)
        #expect(Set(rows.map(\.id)).count == rows.count)
    }

    @Test func headingsAndNotebooksAreHeadings() {
        let rows = flattened(SidebarRow.rows(for: sidebarLibrary()))
        #expect(rows.filter(\.isHeading).map(\.id) == ["heading:favorites", "tree:nb-1", "tree:nb-2", "heading:archive", "heading:trash"])
    }

    @Test func aNotebookInTheTrashIsARowLikeAnyOtherThere() {
        let library = Library(notes: [sidebarNote("nb-1", .notebook), sidebarNote("nb-9", .notebook, at: 1, trashed: true)])
        let rows = flattened(SidebarRow.rows(for: library))
        #expect(rows.map(\.id) == ["tree:nb-1", "heading:trash", "trash:nb-9"])
        #expect(rows.last?.isHeading == false)
    }
}

/// Where a dragged note lands. The sidebar's top rows here are Favorites
/// (0), nb-1 (1), nb-2 (2), Archive (3) and Trash (4), and nb-1 holds
/// section[page-a[child] page-b page-c], list and board.
struct SidebarDropTests {
    private let library = sidebarLibrary()
    private var rows: [SidebarRow] { SidebarRow.rows(for: library) }

    private func land(_ noteID: String, in target: String?, at index: Int?, library: Library? = nil) -> SidebarLanding? {
        let library = library ?? self.library
        let rows = SidebarRow.rows(for: library)
        guard let dragged = library.note(noteID) else { return nil }
        let row = target.flatMap { id in flattened(rows).first { $0.id == id } }
        if target != nil, row == nil { return nil }
        return SidebarDrop.landing(of: dragged, in: row, at: index, rows: rows, library: library)
    }

    private func landing(_ parent: String?, before: String?, in shown: String?, at index: Int?) -> SidebarLanding {
        SidebarLanding(parentID: parent, beforeID: before, shownIn: shown, shownAt: index)
    }

    /// Where notes that are not in the library yet, files being imported,
    /// would land.
    private func landNew(in target: String?, at index: Int?) -> SidebarLanding? {
        let row = target.flatMap { id in flattened(rows).first { $0.id == id } }
        if target != nil, row == nil { return nil }
        return SidebarDrop.landing(ofNewNotesIn: row, at: index, rows: rows, library: library)
    }

    @Test func newNotesLandWhereANoteWould() {
        // On a row that holds notes: inside it. Between two rows: at the line.
        #expect(landNew(in: "tree:section", at: nil) == landing("section", before: nil, in: "tree:section", at: nil))
        #expect(landNew(in: "tree:page-b", at: nil) == landing("page-b", before: nil, in: "tree:page-b", at: nil))
        #expect(landNew(in: "tree:section", at: 1) == landing("section", before: "page-b", in: "tree:section", at: 1))
        #expect(landNew(in: "tree:section", at: 3) == landing("section", before: nil, in: "tree:section", at: 3))
        // On a to-do list: beside it, after it.
        #expect(landNew(in: "tree:list", at: nil) == landing("nb-1", before: "board", in: "tree:nb-1", at: 2))
        // Between two notebooks: the end of the one above.
        #expect(landNew(in: nil, at: 2) == landing("nb-1", before: nil, in: "tree:nb-1", at: nil))
    }

    @Test func newNotesDoNotLandOnAHeadingOrOutsideTheTree() {
        #expect(landNew(in: "heading:favorites", at: nil) == nil)
        #expect(landNew(in: "favorites:page-a", at: nil) == nil)
        #expect(landNew(in: "archive:old", at: nil) == nil)
        #expect(landNew(in: "trash:gone", at: nil) == nil)
        #expect(landNew(in: nil, at: nil) == nil)
    }

    @Test func betweenTwoRowsItGoesBeforeTheOneBelow() {
        #expect(land("loose", in: "tree:section", at: 1) == landing("section", before: "page-b", in: "tree:section", at: 1))
        #expect(land("loose", in: "tree:section", at: 0) == landing("section", before: "page-a", in: "tree:section", at: 0))
        // Past the last row is the end.
        #expect(land("loose", in: "tree:section", at: 3) == landing("section", before: nil, in: "tree:section", at: 3))
    }

    @Test func onARowThatHoldsNotesItGoesInsideAtTheEnd() {
        #expect(land("loose", in: "tree:section", at: nil) == landing("section", before: nil, in: "tree:section", at: nil))
        #expect(land("loose", in: "tree:page-b", at: nil) == landing("page-b", before: nil, in: "tree:page-b", at: nil))
        #expect(land("loose", in: "tree:nb-1", at: nil) == landing("nb-1", before: nil, in: "tree:nb-1", at: nil))
    }

    @Test func onAToDoListOrTheBoardItGoesAfterIt() {
        // They show a board, not what is under them, so nothing is put inside.
        #expect(land("loose", in: "tree:list", at: nil) == landing("nb-1", before: "board", in: "tree:nb-1", at: 2))
        #expect(land("loose", in: "tree:board", at: nil) == landing("nb-1", before: nil, in: "tree:nb-1", at: 3))
        #expect(land("loose", in: "tree:list", at: 0) == nil)
    }

    @Test func atTheTopItGoesToTheEndOfTheNotebookAbove() {
        #expect(land("loose", in: nil, at: 2) == landing("nb-1", before: nil, in: "tree:nb-1", at: nil))
        #expect(land("page-b", in: nil, at: 3) == landing("nb-2", before: nil, in: "tree:nb-2", at: nil))
        #expect(land("page-b", in: nil, at: 5) == landing("nb-2", before: nil, in: "tree:nb-2", at: nil))
        // Above the first notebook there is none above: the first one.
        #expect(land("page-b", in: nil, at: 0) == landing("nb-1", before: nil, in: "tree:nb-1", at: nil))
        #expect(land("page-b", in: nil, at: 1) == landing("nb-1", before: nil, in: "tree:nb-1", at: nil))
    }

    @Test func neverInsideItselfOrWhatIsUnderIt() {
        #expect(land("page-a", in: "tree:page-a", at: nil) == nil)
        #expect(land("page-a", in: "tree:child", at: nil) == nil)
        #expect(land("section", in: "tree:page-a", at: 0) == nil)
        #expect(land("section", in: "tree:section", at: 1) == nil)
    }

    @Test func movedDownAmongItsNeighboursItLandsWhereTheLineShowed() {
        // The rows it is counted against still hold it.
        #expect(land("page-a", in: "tree:section", at: 2) == landing("section", before: "page-c", in: "tree:section", at: 2))
        #expect(land("page-a", in: "tree:section", at: 3) == landing("section", before: nil, in: "tree:section", at: 3))
        #expect(land("page-c", in: "tree:section", at: 0) == landing("section", before: "page-a", in: "tree:section", at: 0))
    }

    @Test func letGoWhereItIsItStaysThere() {
        // Just above itself and just below itself are the same place.
        #expect(land("page-b", in: "tree:section", at: 1) == landing("section", before: "page-c", in: "tree:section", at: 1))
        #expect(land("page-b", in: "tree:section", at: 2) == landing("section", before: "page-c", in: "tree:section", at: 2))
        #expect(land("page-c", in: "tree:section", at: 2) == landing("section", before: nil, in: "tree:section", at: 2))
        #expect(land("nb-1", in: nil, at: 1) == landing(nil, before: "nb-2", in: nil, at: 1))
        #expect(land("nb-2", in: nil, at: 2) == landing(nil, before: nil, in: nil, at: 2))
    }

    @Test func nothingGoesIntoFavoritesArchiveOrTrash() {
        for target in ["heading:favorites", "favorites:page-a", "heading:archive", "archive:old", "heading:trash", "trash:gone"] {
            #expect(land("loose", in: target, at: nil) == nil, "\(target)")
            #expect(land("loose", in: target, at: 0) == nil, "\(target)")
            #expect(land("nb-2", in: target, at: nil) == nil, "\(target)")
        }
    }

    @Test func aNotebookGoesAmongTheNotebooks() {
        #expect(land("nb-2", in: nil, at: 1) == landing(nil, before: "nb-1", in: nil, at: 1))
        #expect(land("nb-1", in: nil, at: 3) == landing(nil, before: nil, in: nil, at: 3))
        // Not above Favorites and not below Archive: the nearest place among the notebooks.
        #expect(land("nb-2", in: nil, at: 0) == landing(nil, before: "nb-1", in: nil, at: 1))
        #expect(land("nb-1", in: nil, at: 5) == landing(nil, before: nil, in: nil, at: 3))
    }

    @Test func aNotebookHeldOverAnotherGoesAfterIt() {
        let three = Library(notes: [
            sidebarNote("nb-1", .notebook, at: 0), sidebarNote("nb-2", .notebook, at: 1), sidebarNote("nb-3", .notebook, at: 2),
            sidebarNote("page", in: "nb-1"),
        ])
        #expect(land("nb-3", in: "tree:nb-1", at: nil, library: three) == landing(nil, before: "nb-2", in: nil, at: 1))
        #expect(land("nb-3", in: "tree:page", at: nil, library: three) == landing(nil, before: "nb-2", in: nil, at: 1))
        #expect(land("nb-3", in: "tree:nb-1", at: 0, library: three) == landing(nil, before: "nb-2", in: nil, at: 1))
        // On itself, or among its own rows, is nowhere.
        #expect(land("nb-1", in: "tree:nb-1", at: nil, library: three) == nil)
        #expect(land("nb-1", in: "tree:page", at: nil, library: three) == nil)
    }

    @Test func aNoteInArchiveOrTrashDoesNotMove() {
        #expect(land("old", in: "tree:nb-2", at: nil) == nil)
        #expect(land("gone", in: "tree:nb-2", at: nil) == nil)
    }
}
