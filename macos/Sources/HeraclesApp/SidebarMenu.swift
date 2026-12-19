import AppKit
import HeraclesCore
import SwiftUI

/// Something a row's menu does.
enum SidebarAction: Equatable, Sendable {
    case create(NoteKind, in: String)
    case rename(String)
    case duplicate(String)
    case setFavorited(String, Bool)
    case copyLink(String)
    case move(String, toNotebook: String)
    case setArchived(String, Bool)
    case trash(String)
    case restore(String)
    case delete(String)
    case emptyTrash
}

/// One line of a row's menu: something to do, a menu of more lines, or a
/// separator.
///
/// The menus are described once, as plain values. The outline view draws
/// them as an `NSMenu` and the search results as a SwiftUI menu, and both
/// offer the same things in the same order.
struct SidebarMenuEntry: Equatable, Sendable {
    var title: String
    var action: SidebarAction?
    /// True for what cannot be taken back.
    var isDestructive = false
    var children: [SidebarMenuEntry] = []

    static let separator = SidebarMenuEntry(title: "")

    var isSeparator: Bool { title.isEmpty }

    /// What the menu of a note's row holds.
    static func entries(for note: Note, notebooks: [Note]) -> [SidebarMenuEntry] {
        let id = note.id
        if note.trashed {
            return [
                SidebarMenuEntry(title: "Put Back", action: .restore(id)),
                SidebarMenuEntry(title: "Delete Permanently", action: .delete(id), isDestructive: true),
                .separator,
                SidebarMenuEntry(title: "Empty Trash", action: .emptyTrash, isDestructive: true),
            ]
        }
        if note.kind == .notebook, !note.archived {
            return [
                SidebarMenuEntry(title: "New Page", action: .create(.page, in: id)),
                SidebarMenuEntry(title: "New Section", action: .create(.section, in: id)),
                SidebarMenuEntry(title: "New To-Do List", action: .create(.todoList, in: id)),
                SidebarMenuEntry(title: "New Whiteboard", action: .create(.whiteboard, in: id)),
                SidebarMenuEntry(title: "New Mind Map", action: .create(.mindMap, in: id)),
                .separator,
                SidebarMenuEntry(title: "Rename…", action: .rename(id)),
                SidebarMenuEntry(title: "Delete Notebook", action: .delete(id), isDestructive: true),
            ]
        }
        var entries: [SidebarMenuEntry] = []
        // A to-do list, the GitHub board and a PDF hold no notes.
        if note.kind.holdsNotes {
            entries += [
                SidebarMenuEntry(title: "New Page Inside", action: .create(.page, in: id)),
                SidebarMenuEntry(title: "New To-Do List Inside", action: .create(.todoList, in: id)),
                SidebarMenuEntry(title: "New Whiteboard Inside", action: .create(.whiteboard, in: id)),
                SidebarMenuEntry(title: "New Mind Map Inside", action: .create(.mindMap, in: id)),
                .separator,
            ]
        }
        entries.append(SidebarMenuEntry(title: "Rename…", action: .rename(id)))
        // The GitHub board is one to a library: its cards are issues.
        if note.kind != .githubBoard {
            entries.append(SidebarMenuEntry(title: "Duplicate", action: .duplicate(id)))
        }
        entries += [
            SidebarMenuEntry(
                title: note.favorited ? "Remove from Favorites" : "Add to Favorites", action: .setFavorited(id, !note.favorited)),
            SidebarMenuEntry(title: "Copy Link", action: .copyLink(id)),
            SidebarMenuEntry(
                title: "Move to Notebook",
                children: notebooks.map { SidebarMenuEntry(title: $0.displayTitle, action: .move(id, toNotebook: $0.id)) }),
            .separator,
            SidebarMenuEntry(title: note.archived ? "Unarchive" : "Archive", action: .setArchived(id, !note.archived)),
            SidebarMenuEntry(title: "Move to Trash", action: .trash(id), isDestructive: true),
        ]
        return entries
    }
}

/// A menu's entries as SwiftUI draws them.
struct SidebarMenuItems: View {
    let entries: [SidebarMenuEntry]
    let perform: @MainActor (SidebarAction) -> Void

    var body: some View {
        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
            if entry.isSeparator {
                Divider()
            } else if !entry.children.isEmpty {
                Menu(entry.title) { SidebarMenuItems(entries: entry.children, perform: perform) }
            } else {
                Button(entry.title, role: entry.isDestructive ? .destructive : nil) {
                    if let action = entry.action { perform(action) }
                }
            }
        }
    }
}

/// Does what a menu's entries say, for one window.
@MainActor
struct SidebarActions {
    let model: AppModel
    /// The note the window shows.
    var selection: () -> String?
    /// Show a note, or with `nil` let go of one that is gone.
    var select: (String?) -> Void
    /// Ask for a note's new name.
    var rename: (Note) -> Void
    var pasteboard: NSPasteboard = .general

    func perform(_ action: SidebarAction) {
        switch action {
        case .create(let kind, let parent):
            if let note = model.createNote(kind, in: parent) { select(note.id) }
        case .rename(let id):
            if let note = model.library.note(id) { rename(note) }
        case .duplicate(let id):
            if let copy = model.duplicate(id) { select(copy.id) }
        case .setFavorited(let id, let favorited):
            model.setFavorited(id, favorited)
        case .copyLink(let id):
            pasteboard.clearContents()
            pasteboard.setString(AppLink(noteID: id, blockID: nil).url.absoluteString, forType: .string)
        case .move(let id, let notebook):
            model.move(id, to: notebook)
        case .setArchived(let id, let archived):
            model.setArchived(id, archived)
        case .trash(let id):
            model.trash(id)
        case .restore(let id):
            model.restore(id)
        case .delete(let id):
            letGo(of: model.delete(id))
        case .emptyTrash:
            letGo(of: model.emptyTrash())
        }
    }

    /// The window stops showing a note that is gone for good.
    private func letGo(of deleted: [String]) {
        if let shown = selection(), deleted.contains(shown) { select(nil) }
    }
}
