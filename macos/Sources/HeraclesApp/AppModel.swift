import Foundation
import HeraclesCore
import Observation

/// Something that holds work the library does not have yet: the editor of
/// a page, a whiteboard, or a mind map. The app waits for each before it
/// quits.
@MainActor
protocol Flushable: AnyObject {
    /// Save, and wait for any save still on its way.
    func flush() async
}

/// The latest save of a note's content, as the change feed reported it.
public struct DocumentChange: Equatable, Sendable {
    public var revision: Int64
    /// Whatever the saver passed. An editor passes its own id, so it can
    /// tell its own save from another window's.
    public var origin: String?
}

/// The app's one view of the library, shared by every window.
///
/// Nothing here is the source of truth. The core is. This model keeps a copy
/// of the note list for the views to read, and replaces it whenever the
/// core's change feed says something changed, whoever changed it. That is
/// what keeps two windows in step without either knowing about the other.
@MainActor
@Observable
public final class AppModel {
    public let store: Store
    public private(set) var library: Library
    /// Why the last action failed, in words for the user. `nil` after a success.
    public var lastError: String?
    /// The names of the PDFs that are being imported, for the sidebar to
    /// say so: a long one takes a while to read.
    public private(set) var importing: [String] = []
    /// A link the app was asked to open. The frontmost window takes it.
    public var pendingLink: AppLink?
    /// A task someone asked to see. Whichever window sees it first opens
    /// the task's own window, or brings it forward if it is open already.
    public var taskToShow: TaskWindowID?
    /// The app's dealings with GitHub. It talks to nobody until the app
    /// starts it: a model made in a test never reaches GitHub.
    let github: GitHubModel

    private var documentChanges: [String: DocumentChange] = [:]
    private var boardVersions: [String: Int] = [:]
    /// Called after each batch of changes, for work that follows the data
    /// without being shown: rescheduling reminders.
    @ObservationIgnored var afterChange: (() -> Void)?
    /// The mind map just made, which the first pane to show it opens with
    /// the caret in its centre, and then forgets.
    @ObservationIgnored var freshMindMap: String?
    /// The library kept in a folder, when one was chosen.
    @ObservationIgnored var libraryFolder: LibraryFolderSync?
    @ObservationIgnored private var feed: FeedObserver?
    @ObservationIgnored private let editors = NSHashTable<AnyObject>.weakObjects()

    public init(store: Store) throws {
        self.store = store
        library = Library(notes: try store.listNotes())
        github = GitHubModel(store: store)
        let feed = FeedObserver { [weak self] changes in self?.apply(changes) }
        self.feed = feed
        _ = store.subscribe(observer: feed)
        // A change the person made that GitHub did not take is said the
        // way any failed action is.
        github.tell = { [weak self] message in self?.lastError = message }
    }

    // MARK: The change feed

    private func apply(_ changes: [Change]) {
        var notesChanged = false
        for change in changes {
            switch change {
            case .notesChanged:
                notesChanged = true
            case .notesDeleted(let ids):
                notesChanged = true
                for id in ids {
                    documentChanges[id] = nil
                    boardVersions[id] = nil
                }
            case .documentChanged(let noteID, let revision, let origin):
                // Batches from other threads can arrive out of step with
                // ones made here. The revision says which is newer.
                if revision >= documentChanges[noteID]?.revision ?? 0 {
                    documentChanges[noteID] = DocumentChange(revision: revision, origin: origin)
                }
            case .boardChanged(let todoListID):
                boardVersions[todoListID, default: 0] += 1
            }
        }
        if notesChanged, let notes = try? store.listNotes() {
            library = Library(notes: notes)
        }
        afterChange?()
    }

    /// The latest save of a note's content this session, if there was one.
    public func documentChange(for noteID: String) -> DocumentChange? { documentChanges[noteID] }

    /// A number that goes up each time a todo list's board changes. A board
    /// view reloads when it does.
    public func boardVersion(for todoListID: String) -> Int { boardVersions[todoListID] ?? 0 }

    // MARK: Actions

    /// Run a write. A failure is kept in `lastError` for the window to show.
    @discardableResult
    func attempt<T>(_ work: () throws -> T) -> T? {
        do {
            let value = try work()
            lastError = nil
            return value
        } catch {
            lastError = Self.words(for: error)
            return nil
        }
    }

    /// Why something failed, in words for the user. The core's errors are
    /// said in its own words, without the name of the kind of error around
    /// them.
    nonisolated static func words(for error: any Error) -> String {
        if let error = error as? CoreError {
            switch error {
            case .NotFound(let message), .Invalid(let message), .LastNotebook(let message), .Database(let message),
                .Io(let message), .Document(let message), .Join(let message):
                return message
            }
        }
        return (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    }

    @discardableResult
    public func createNote(_ kind: NoteKind, in parentID: String?, title: String? = nil) -> Note? {
        let note = attempt { try store.createNote(new: NewNote(kind: kind, parentId: parentID, title: title)) }
        if let note, kind == .mindMap { freshMindMap = note.id }
        return note
    }

    public func rename(_ id: String, to title: String) {
        attempt { try store.renameNote(id: id, title: title) }
    }

    public func setIcon(_ id: String, to icon: String?) {
        attempt { try store.setNoteIcon(id: id, icon: icon) }
    }

    public func setFavorited(_ id: String, _ favorited: Bool) {
        attempt { try store.setNoteFavorited(id: id, favorited: favorited) }
    }

    public func setArchived(_ id: String, _ archived: Bool) {
        attempt { try store.setNoteArchived(id: id, archived: archived) }
    }

    public func trash(_ id: String) {
        attempt { try store.trashNote(id: id) }
    }

    public func restore(_ id: String) {
        attempt { try store.restoreNote(id: id) }
    }

    /// Delete for good. Returns every id that went, so views can let go of them.
    @discardableResult
    public func delete(_ id: String) -> [String] {
        attempt { try store.deleteNote(id: id) } ?? []
    }

    @discardableResult
    public func emptyTrash() -> [String] {
        attempt { try store.emptyTrash() } ?? []
    }

    public func move(_ id: String, to parentID: String?, before siblingID: String? = nil) {
        attempt { try store.moveNote(id: id, parentId: parentID, beforeId: siblingID) }
    }

    @discardableResult
    public func duplicate(_ id: String) -> Note? {
        attempt { try store.duplicateNote(id: id) }
    }

    public func document(for noteID: String) -> StoredDocument? {
        attempt { try store.getDocument(noteId: noteID) } ?? nil
    }

    public func saveDocument(_ noteID: String, content: String, origin: String?) {
        attempt { try store.saveDocument(noteId: noteID, content: content, origin: origin) }
    }

    /// Save a note's content from an editor, naming the revision the
    /// editor's content was made from: the one it last loaded, or the one
    /// its own last save became. If a version from the library folder was
    /// stored since, the core keeps that version as a copy beside the note
    /// before this save writes over it. Otherwise, and always with no
    /// folder, this is `saveDocument(_:content:origin:)`. Returns what was
    /// stored, or nil when the save failed.
    @discardableResult
    public func saveDocument(_ noteID: String, content: String, origin: String?, basedOn revision: Int64) -> StoredDocument? {
        attempt { try store.saveDocumentFrom(noteId: noteID, content: content, origin: origin, basedOn: revision) }
    }

    /// Call `heard` after each round that brings pictures or PDFs here, for
    /// as long as it returns true: what shows a picture or a PDF that had
    /// not arrived asks for it again. With no library folder, never.
    func whenFilesArrive(_ heard: @escaping @MainActor @Sendable () -> Bool) {
        guard let sync = libraryFolder else { return }
        withObservationTracking {
            _ = sync.arrivals
        } onChange: { [weak self] in
            // Told before the number changes: what arrived is looked for
            // once it has.
            Task { @MainActor in
                guard heard() else { return }
                self?.whenFilesArrive(heard)
            }
        }
    }

    public func search(_ query: String) -> [SearchHit] {
        (try? store.searchNotes(query: query, limit: 50)) ?? []
    }

    // MARK: Imports in flight

    func beginImporting(_ name: String) {
        importing.append(name)
    }

    func endImporting(_ name: String) {
        if let index = importing.firstIndex(of: name) { importing.remove(at: index) }
    }

    /// What the foot of the sidebar says while PDFs come in, or `nil` when
    /// none is.
    nonisolated static func importingLabel(_ names: [String]) -> String? {
        switch names.count {
        case 0: nil
        case 1: "Importing \(names[0])…"
        default: "Importing \(names.count) PDFs…"
        }
    }

    /// Read the note list again now. For after a write made on another
    /// thread, whose word of itself arrives a moment later.
    func reloadLibrary() {
        if let notes = try? store.listNotes() {
            library = Library(notes: notes)
        }
    }

    /// The private folder in the data directory where library files are
    /// copied to and from the library folder, or nil if it cannot be made.
    var privateFolder: URL? {
        (try? store.folderPrivateDir()).map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    // MARK: Editors

    func register(_ editor: any Flushable) {
        editors.add(editor)
    }

    /// The open editors of one kind: for one view of a note to reach the
    /// others.
    func editors<Editor>(_ kind: Editor.Type) -> [Editor] {
        editors.allObjects.compactMap { $0 as? Editor }
    }

    /// Have every open editor send any change it is still holding, and wait
    /// until each has. Called before the app quits, so the last thing typed
    /// is saved.
    public func flushEditors() async {
        for editor in editors.allObjects {
            await (editor as? any Flushable)?.flush()
        }
    }

    /// What the library is owed before the app quits, in this order.
    public func prepareToQuit() async {
        // Every editor hands over what it is holding.
        await flushEditors()
        // What has been sent to GitHub is given a few seconds to be
        // answered. What is not answered by then is seen at the next
        // look: nothing of it was recorded on the asking.
        for _ in 0..<50 where github.busy > 0 {
            try? await Task.sleep(for: .milliseconds(100))
        }
        // The library folder is given one last round, for at most ten
        // seconds. If the folder takes longer the app quits all the same:
        // the working copy is whole, and the next launch carries on.
        _ = await libraryFolder?.lastRound()
        // Last, all of it is put into the database file itself. SQLite
        // keeps each change in a log beside the database until the
        // database is closed, and an app that exits never closes it. So
        // that the library is whole in `heracles.db` while the app is not
        // running, it is asked for here. A failure loses nothing: the log
        // stays, and is folded in when the library is next opened.
        try? store.checkpoint()
    }
}

/// Carries the core's change feed onto the main actor. The core calls
/// `onChanges` on whichever thread made the write.
private final class FeedObserver: ChangeObserver, @unchecked Sendable {
    private let handler: @MainActor ([Change]) -> Void

    init(handler: @escaping @MainActor ([Change]) -> Void) {
        self.handler = handler
    }

    func onChanges(changes: [Change]) {
        if Thread.isMainThread {
            // Already there, so the views are current by the time the call
            // that made the write returns.
            MainActor.assumeIsolated { handler(changes) }
        } else {
            let handler = handler
            Task { @MainActor in handler(changes) }
        }
    }
}
