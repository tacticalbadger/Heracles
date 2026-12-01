import HeraclesCore

/// One row of the sidebar: a heading, or a note in one of its sections.
///
/// The rows are made from the library as plain values, so that what the
/// sidebar lists, and where a dragged note may land, can be worked out and
/// tested with no view in sight.
struct SidebarRow: Equatable, Sendable, Identifiable {
    /// The section a row is in. A note can be in two: a favorite is listed
    /// under Favorites and in its notebook.
    enum Place: String, Sendable {
        case favorites, tree, archive, trash
    }

    /// The row's own name: `tree:<note id>`, `favorites:<note id>`, and
    /// `heading:favorites` for a heading that is not a note.
    let id: String
    let place: Place
    /// `nil` for the headings Favorites, Archive and Trash.
    let note: Note?
    let title: String
    var children: [SidebarRow] = []

    /// True for the heading of a section. A notebook is one.
    var isHeading: Bool { note == nil || note?.kind == .notebook }

    /// The sidebar's rows for a library: Favorites, each notebook with its
    /// tree, Archive, Trash. The three that are not notebooks are left out
    /// while they hold nothing.
    static func rows(for library: Library) -> [SidebarRow] {
        func row(_ note: Note, in place: Place) -> SidebarRow {
            SidebarRow(id: "\(place.rawValue):\(note.id)", place: place, note: note, title: note.displayTitle)
        }
        func tree(_ node: LibraryNode) -> SidebarRow {
            var made = row(node.note, in: .tree)
            made.children = node.children.map(tree)
            return made
        }
        func section(_ place: Place, _ title: String, _ notes: [Note]) -> [SidebarRow] {
            guard !notes.isEmpty else { return [] }
            let rows = notes.map { row($0, in: place) }
            return [SidebarRow(id: "heading:\(place.rawValue)", place: place, note: nil, title: title, children: rows)]
        }
        return section(.favorites, "Favorites", library.favorites)
            + library.notebooks.map(tree)
            + section(.archive, "Archive", library.archived)
            + section(.trash, "Trash", library.trashed)
    }
}
