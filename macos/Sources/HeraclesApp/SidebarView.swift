import HeraclesCore
import SwiftUI

extension Note {
    /// The symbol shown for a note with no icon of its own.
    var symbol: String {
        switch kind {
        case .notebook: "books.vertical"
        case .section: "folder"
        case .page: "doc.text"
        case .todoList: "checklist"
        case .githubBoard: "rectangle.split.3x1"
        }
    }

    var displayTitle: String { title.isEmpty ? "Untitled" : title }
}

struct NoteLabel: View {
    let note: Note

    var body: some View {
        Label {
            Text(note.displayTitle).lineLimit(1)
        } icon: {
            if let icon = note.icon, !icon.isEmpty {
                Text(icon)
            } else {
                Image(systemName: note.symbol)
            }
        }
    }
}

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Binding var selection: String?
    let searchText: String
    @State private var renaming: Note?
    @State private var newTitle = ""

    var body: some View {
        List(selection: $selection) {
            if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                library
            } else {
                results
            }
        }
        .listStyle(.sidebar)
        .alert("Rename", isPresented: isRenaming, presenting: renaming) { note in
            TextField("Title", text: $newTitle)
            Button("Rename") { model.rename(note.id, to: newTitle) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var isRenaming: Binding<Bool> {
        Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    }

    @ViewBuilder private var library: some View {
        if !model.library.favorites.isEmpty {
            Section("Favorites") {
                ForEach(model.library.favorites, id: \.id) { note in
                    row(note)
                }
            }
        }
        ForEach(model.library.notebooks) { notebook in
            Section {
                OutlineGroup(notebook.children, children: \.disclosedChildren) { node in
                    row(node.note)
                }
            } header: {
                NoteLabel(note: notebook.note)
                    .contextMenu { noteMenu(notebook.note) }
            }
        }
        if !model.library.archived.isEmpty {
            Section("Archive") {
                ForEach(model.library.archived, id: \.id) { note in
                    row(note)
                }
            }
        }
        if !model.library.trashed.isEmpty {
            Section("Trash") {
                ForEach(model.library.trashed, id: \.id) { note in
                    row(note)
                }
            }
        }
    }

    @ViewBuilder private var results: some View {
        let hits = model.search(searchText)
        if hits.isEmpty {
            Text("No notes match").foregroundStyle(.secondary)
        }
        ForEach(hits, id: \.note.id) { hit in
            VStack(alignment: .leading, spacing: 2) {
                NoteLabel(note: hit.note)
                snippet(hit).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            .tag(hit.note.id)
            .contextMenu { noteMenu(hit.note) }
        }
    }

    private func snippet(_ hit: SearchHit) -> Text {
        hit.snippet.reduce(Text("")) { text, part in
            text + (part.matched ? Text(part.text).bold().foregroundStyle(.primary) : Text(part.text))
        }
    }

    private func row(_ note: Note) -> some View {
        NoteLabel(note: note)
            .tag(note.id)
            .contextMenu { noteMenu(note) }
    }

    private func startRenaming(_ note: Note) {
        newTitle = note.title
        renaming = note
    }

    /// What a menu's entries do in this window.
    private var actions: SidebarActions {
        SidebarActions(model: model, selection: { selection }, select: { selection = $0 }, rename: startRenaming)
    }

    private func noteMenu(_ note: Note) -> some View {
        SidebarMenuItems(
            entries: SidebarMenuEntry.entries(for: note, notebooks: model.library.notebooks.map(\.note)),
            perform: actions.perform)
    }
}
