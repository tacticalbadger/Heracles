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
}
