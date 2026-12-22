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
        case .pdf: "doc.richtext"
        case .whiteboard: "rectangle.3.group"
        case .mindMap: "point.3.connected.trianglepath.dotted"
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
    @Binding var searchText: String
    @State private var renaming: Note?
    /// The title in the Rename alert, and the one it opened with.
    @State private var newTitle = FieldText("")
    /// Import files let go on the sidebar, where they were let go.
    var importFiles: @MainActor (_ files: [URL], _ parentID: String?, _ beforeID: String?) -> Void = { _, _, _ in }
    /// Open the sheet of File ▸ Library Location… in this window.
    var showLibraryLocation: @MainActor () -> Void = {}

    private var isSearching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            SidebarSearchField(text: $searchText)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            ZStack {
                // The library is listed by the system's outline view, where
                // a note can be dragged to a new place. It stays while a
                // search covers it, so that what was open in it stays open.
                SidebarOutline(
                    library: model.library, selection: $selection, menuEntries: menuEntries, perform: actions.perform,
                    move: { model.move($0, to: $1, before: $2) }, importFiles: importFiles
                )
                .opacity(isSearching ? 0 : 1)
                .allowsHitTesting(!isSearching)
                if isSearching {
                    List(selection: $selection) { results }
                        .listStyle(.sidebar)
                }
            }
            // A PDF is read off to the side, and a long one takes a while.
            if let importing = AppModel.importingLabel(model.importing) {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(importing).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            }
            // Something is wrong with the library's folder. A click opens
            // the sheet, which says more.
            if let attention = model.libraryFolder?.attention {
                Button(action: showLibraryLocation) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.icloud")
                        Text(attention).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .accessibilityLabel(attention)
                .accessibilityHint("Opens Library Location")
                // The whole line, which two lines may cut short.
                .help(attention)
            }
        }
        .alert("Rename", isPresented: isRenaming, presenting: renaming) { note in
            TextField("Title", text: Binding(get: { newTitle.shown }, set: { newTitle.type($0) }))
            // With the title as the alert opened with it, nothing is
            // written: the note may have been renamed elsewhere meanwhile.
            Button("Rename") { if let title = newTitle.blur() { model.rename(note.id, to: title) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var isRenaming: Binding<Bool> {
        Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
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

    private func startRenaming(_ note: Note) {
        newTitle = FieldText(note.title)
        newTitle.focus()
        renaming = note
    }

    /// What a menu's entries do in this window.
    private var actions: SidebarActions {
        SidebarActions(model: model, selection: { selection }, select: { selection = $0 }, rename: startRenaming)
    }

    /// What the menu of a note's row holds, here and in the outline view.
    private func menuEntries(_ note: Note) -> [SidebarMenuEntry] {
        SidebarMenuEntry.entries(for: note, notebooks: model.library.notebooks.map(\.note))
    }

    private func noteMenu(_ note: Note) -> some View {
        SidebarMenuItems(entries: menuEntries(note), perform: actions.perform)
    }
}
