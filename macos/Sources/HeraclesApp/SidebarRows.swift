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

    /// True for the heading of a section. A notebook in the tree is one. A
    /// notebook in the Trash is a row there like any other.
    var isHeading: Bool { note == nil || (note?.kind == .notebook && place == .tree) }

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

/// Where a drop would put a note: in the core's terms, and in the outline
/// view's, which shows the person where it is going.
struct SidebarLanding: Equatable, Sendable {
    /// The note it goes inside. `nil` for a notebook, among the notebooks.
    var parentID: String?
    /// The neighbour it goes before. `nil` for the end.
    var beforeID: String?
    /// The row the drop is shown on or in. `nil` for the top of the sidebar.
    var shownIn: String?
    /// The place among that row's rows. `nil` for "on it".
    var shownAt: Int?
}

enum SidebarDrop {
    /// Where a dragged note would land, or `nil` when it may not go there.
    /// `target` is the row the drop is proposed for (`nil` for the top of
    /// the sidebar) and `index` the place among its rows (`nil` for "on it").
    static func landing(
        of dragged: Note, in target: SidebarRow?, at index: Int?, rows: [SidebarRow], library: Library
    ) -> SidebarLanding? {
        // What is in Archive or Trash is put back from its menu, not dragged out.
        guard !dragged.trashed, !dragged.archived else { return nil }
        if let target, target.place != .tree { return nil }
        return dragged.kind == .notebook
            ? notebookLanding(of: dragged, in: target, at: index, rows: rows)
            : noteLanding(of: dragged, in: target, at: index, rows: rows, library: library)
    }

    /// Where notes that are not in the library yet would land: files being
    /// imported, let go at a place in the sidebar. They land where a page
    /// dragged there would.
    static func landing(ofNewNotesIn target: SidebarRow?, at index: Int?, rows: [SidebarRow], library: Library) -> SidebarLanding? {
        if let target, target.place != .tree { return nil }
        return noteLanding(of: nil, in: target, at: index, rows: rows, library: library)
    }

    /// A notebook goes among the notebooks and nowhere else.
    private static func notebookLanding(of dragged: Note, in target: SidebarRow?, at index: Int?, rows: [SidebarRow]) -> SidebarLanding? {
        let notebooks = rows.indices.filter { rows[$0].note?.kind == .notebook }
        guard let first = notebooks.first, let last = notebooks.last else { return nil }
        var place: Int
        if let target {
            // Held over a notebook or anything in one, it goes after that notebook.
            guard let over = rows.firstIndex(where: { $0.holds(target.id) }), rows[over].note?.id != dragged.id else { return nil }
            place = over + 1
        } else {
            guard let index else { return nil }
            place = index
        }
        // Favorites is above the notebooks, and Archive and Trash are below.
        place = min(max(place, first), last + 1)
        return SidebarLanding(parentID: nil, beforeID: neighbour(at: place, in: rows, dragged: dragged), shownIn: nil, shownAt: place)
    }

    /// `dragged` is `nil` for a note that is not in the library yet.
    private static func noteLanding(
        of dragged: Note?, in target: SidebarRow?, at index: Int?, rows: [SidebarRow], library: Library
    ) -> SidebarLanding? {
        let parent: SidebarRow
        var place: Int?
        if let target {
            guard let over = target.note else { return nil }
            if over.kind.holdsNotes {
                parent = target
                place = index
            } else {
                // A to-do list shows a board, not what is under it. Let go
                // on one, a note goes beside it, after it.
                guard index == nil, let around = rows.lazy.compactMap({ $0.parent(of: target.id) }).first,
                    let at = around.children.firstIndex(where: { $0.id == target.id })
                else { return nil }
                parent = around
                place = at + 1
            }
        } else {
            // Only notebooks are at the top. Between two of them, a note
            // goes to the end of the one above.
            guard let index else { return nil }
            let isNotebook: (SidebarRow) -> Bool = { $0.note?.kind == .notebook }
            guard let above = rows.prefix(max(index, 0)).last(where: isNotebook) ?? rows.first(where: isNotebook) else { return nil }
            parent = above
            place = nil
        }
        // Never inside itself, or inside anything under itself.
        guard let into = parent.note, !library.path(to: into.id).contains(where: { $0.id == dragged?.id }) else { return nil }
        let shown = place.map { min(max($0, 0), parent.children.count) }
        let before = shown.flatMap { neighbour(at: $0, in: parent.children, dragged: dragged) }
        return SidebarLanding(parentID: into.id, beforeID: before, shownIn: parent.id, shownAt: shown)
    }

    /// The note a drop at `place` among `rows` goes before, or `nil` for the
    /// end. The rows still hold the dragged note: let go just above itself
    /// it stays where it is, which is before the row after it.
    private static func neighbour(at place: Int, in rows: [SidebarRow], dragged: Note?) -> String? {
        var place = place
        if let dragged, rows.indices.contains(place), rows[place].note?.id == dragged.id { place += 1 }
        // A heading is no neighbour: after the last notebook comes Archive.
        return rows.indices.contains(place) ? rows[place].note?.id : nil
    }
}

extension NoteKind {
    /// True for the kinds that show the notes inside them. A to-do list and
    /// the GitHub board show a board, a PDF shows its pages, and a
    /// whiteboard and a mind map their canvases.
    var holdsNotes: Bool {
        switch self {
        case .notebook, .section, .page: true
        case .todoList, .githubBoard, .pdf, .whiteboard, .mindMap: false
        }
    }
}

extension SidebarRow {
    /// True when this row is the one named, or holds it at any depth.
    func holds(_ id: String) -> Bool {
        self.id == id || children.contains { $0.holds(id) }
    }

    /// The row directly above the one named, looking down from this one.
    func parent(of id: String) -> SidebarRow? {
        if children.contains(where: { $0.id == id }) { return self }
        return children.lazy.compactMap { $0.parent(of: id) }.first
    }
}
