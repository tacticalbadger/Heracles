import AppKit
import HeraclesCore
import Observation
import UniformTypeIdentifiers

/// One window's state: its panes, and the actions its menus and toolbar
/// perform. The notes themselves live in the shared `AppModel`.
@MainActor
@Observable
public final class Workspace {
    public let model: AppModel
    public var tree = PaneTree()
    public var isSwitcherShown = false
    /// Whether the sheet of File ▸ Library Location… is up in this window.
    public var isLibraryLocationShown = false
    /// Where a note's icon is being chosen: the pane the panel of emoji is
    /// up in. The button by a note's title asks for it here, and so does
    /// the window check, which has no way to press that button.
    public var iconPanel: IconPanel?

    /// A note, in one of the panes showing it.
    public struct IconPanel: Equatable, Sendable {
        public var leafID: String
        public var noteID: String
    }
    /// What the menu bar ticks under Format ▸ Table: the switches of the
    /// table the caret is in, in the pane that has the keyboard. `nil`
    /// when the caret is not in a table.
    public var tableContext: TableContext?
    /// For each note opened by a link to one of its blocks, the block to
    /// bring into view once the note is showing.
    private var reveals: [String: String] = [:]
    /// Goes up each time Find in PDF is chosen. The pane with the keyboard
    /// puts it in its Find field.
    public internal(set) var pdfFindRequests = 0
    /// Where the reader was in each PDF this window has shown: the page and
    /// the zoom. Kept while the app runs, and not between runs.
    @ObservationIgnored var pdfPlaces: [String: PDFPlace] = [:]
    /// The whiteboard showing in each pane that shows one, by the pane's
    /// id. The menu bar acts on the one in the pane with the keyboard.
    var boards: [String: WeakBoard] = [:]
    /// Where the reader was on each whiteboard this window has shown: the
    /// scroll and the zoom. Kept while the app runs.
    @ObservationIgnored var boardPlaces: [String: BoardPlace] = [:]
    /// The mind map showing in each pane that shows one, by the pane's id.
    /// The menu bar acts on the one in the pane with the keyboard.
    var maps: [String: WeakMap] = [:]
    /// Where the reader was on each mind map this window has shown: the
    /// scroll, the zoom and the view. Kept while the app runs.
    @ObservationIgnored var mapPlaces: [String: MapPlaceKept] = [:]
    /// The imports of PDFs that were started here and may still be running.
    @ObservationIgnored var imports: [Task<Void, Never>] = []

    public init(model: AppModel) {
        self.model = model
    }

    public var activeNote: Note? {
        tree.activeNoteID.flatMap { model.library.note($0) }
    }

    // MARK: Opening and closing

    /// Show a note in the focused pane, or in a new pane beside it.
    public func open(_ noteID: String, inSplit target: SplitTarget? = nil) {
        guard model.library.note(noteID) != nil else { return }
        if let target {
            tree.split(tree.focusedLeafID, target, opening: noteID)
        } else {
            tree.open(noteID)
        }
    }

    /// Put the panel of emoji up for a note's icon, in a pane showing the
    /// note. A note in the trash keeps the icon it has.
    public func chooseIcon(for noteID: String, in leafID: String) {
        guard let note = model.library.note(noteID), !note.trashed else { return }
        iconPanel = IconPanel(leafID: leafID, noteID: noteID)
    }

    public func closeActiveTab() {
        if let active = tree.activeNoteID {
            tree.closeTab(active, in: tree.focusedLeafID)
        } else {
            tree.closeLeaf(tree.focusedLeafID)
        }
    }

    /// Open a second pane showing the same note, to look at two parts of it
    /// or to pick another note there.
    public func splitFocused(_ target: SplitTarget) {
        tree.split(tree.focusedLeafID, target, opening: tree.activeNoteID)
    }

    /// Let go of notes that no longer exist. Called whenever the library
    /// changes, whichever window changed it.
    public func libraryChanged() {
        let open = Set(tree.leaves.flatMap(\.tabs))
        let gone = open.filter { model.library.note($0) == nil }
        if !gone.isEmpty {
            tree.remove(notes: gone)
        }
        reveals = reveals.filter { model.library.note($0.key) != nil }
        pdfPlaces = pdfPlaces.filter { model.library.note($0.key) != nil }
        boardPlaces = boardPlaces.filter { model.library.note($0.key) != nil }
        mapPlaces = mapPlaces.filter { model.library.note($0.key) != nil }
    }

    public func follow(_ link: AppLink) {
        guard model.library.note(link.noteID) != nil else { return }
        open(link.noteID)
        reveals[link.noteID] = link.blockID
    }

    public func blockToReveal(in noteID: String) -> String? { reveals[noteID] }

    public func didReveal(in noteID: String) {
        reveals[noteID] = nil
    }

    // MARK: Dragging panes and tabs

    /// The pane or the tab being dragged over this window's panes, while
    /// one is. The panes are covered by what takes the drop for exactly as
    /// long as this is set, so it must never be left set.
    public private(set) var paneDrag: PaneDrag?
    /// Where it would land if it were let go now, which the panes tint.
    public private(set) var paneDropPlace: PaneDropPlace?
    /// Whether the button a drag is made with is still down.
    @ObservationIgnored public var isDragHeld: @MainActor () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }
    @ObservationIgnored private var dragWatch: Timer?
    @ObservationIgnored private var looksThatFoundItUp = 0

    /// A drag has begun. SwiftUI says when one begins and never when one
    /// ends without a drop here, so from now until it ends the button is
    /// looked at several times a second.
    public func beginPaneDrag(_ drag: PaneDrag) {
        endPaneDrag()
        paneDrag = drag
        let watch = Timer(timeInterval: 0.15, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated { self.watchPaneDrag() }
        }
        // The common modes, so that it runs while a drag is tracked.
        RunLoop.main.add(watch, forMode: .common)
        dragWatch = watch
    }

    /// The pointer is over a place. Returns whether what is dragged may
    /// land there, and shows the place if so.
    @discardableResult
    public func hoverPaneDrag(at place: PaneDropPlace) -> Bool {
        guard let paneDrag, tree.accepts(paneDrag, at: place) else {
            if paneDropPlace != nil { paneDropPlace = nil }
            return false
        }
        if paneDropPlace != place { paneDropPlace = place }
        return true
    }

    /// The pointer has left a place. If another was entered first, that
    /// one stays shown.
    public func leavePaneDrop(_ place: PaneDropPlace) {
        if paneDropPlace == place { paneDropPlace = nil }
    }

    /// What is dragged was let go at a place. The drag is over whether or
    /// not it could land there.
    @discardableResult
    public func dropPaneDrag(at place: PaneDropPlace) -> Bool {
        guard let drag = paneDrag else { return false }
        endPaneDrag()
        return tree.drop(drag, at: place)
    }

    /// Something was let go at a place with no drag known to be in flight:
    /// one the window lost track of before its drop arrived. What the drop
    /// carries says what it was.
    @discardableResult
    public func dropPaneDrag(carried text: String, at place: PaneDropPlace) -> Bool {
        endPaneDrag()
        guard let drag = PaneDrag(text: text) else { return false }
        return tree.drop(drag, at: place)
    }

    public func endPaneDrag() {
        dragWatch?.invalidate()
        dragWatch = nil
        looksThatFoundItUp = 0
        if paneDrag != nil { paneDrag = nil }
        if paneDropPlace != nil { paneDropPlace = nil }
    }

    /// One look at the button. A drop arrives a moment after the button
    /// goes up, so the first look that finds it up waits for the second.
    func watchPaneDrag() {
        guard paneDrag != nil else { return }
        if isDragHeld() {
            looksThatFoundItUp = 0
            return
        }
        looksThatFoundItUp += 1
        if looksThatFoundItUp >= 2 { endPaneDrag() }
    }

    // MARK: Creating

    /// Where a new note goes: inside the open note if that can hold notes,
    /// beside it if not, and in the first notebook when nothing is open.
    var parentForNewNotes: String? {
        guard let active = activeNote, !active.trashed else { return nil }
        return active.kind.holdsNotes ? active.id : active.parentId
    }

    @discardableResult
    public func createNote(_ kind: NoteKind) -> Note? {
        guard let note = model.createNote(kind, in: parentForNewNotes) else { return nil }
        if kind != .notebook {
            tree.open(note.id)
        }
        return note
    }

    /// Show the GitHub board, making it the first time: there is one to a
    /// library, and this is the way to it.
    public func openGitHubBoard() {
        if let board = model.attempt({ try model.store.openGithubBoard() }) {
            tree.open(board.id)
        }
    }

    // MARK: Import and export

    /// The kinds of file that can be imported, by extension: whatever the
    /// core reads.
    public static var importExtensions: [String] { HeraclesCore.importExtensions() }

    /// Import files as pages, and show the last one. They go inside
    /// `parentID`, before `siblingID` when one is given and otherwise at
    /// the end. With no parent given they go where a new note would.
    ///
    /// A PDF is not in what this returns. It comes in off to the side, and
    /// lands after the other files: see `Workspace+PDF.swift`.
    @discardableResult
    public func importFiles(_ files: [URL], into parentID: String? = nil, before siblingID: String? = nil) -> [Note] {
        let parent = parentID ?? parentForNewNotes
        var imported: [Note] = []
        var refused: [String] = []
        let pdfs = files.filter(Self.isPDF)
        for file in files where !Self.isPDF(file) {
            // One that cannot be read does not stop the others.
            do {
                let note = try model.store.importFile(path: file.path, parentId: parent)
                imported.append(note)
                // Each goes before the same neighbour, so they stay in order.
                if let siblingID { model.move(note.id, to: note.parentId, before: siblingID) }
            } catch {
                refused.append("\(file.lastPathComponent) (\(AppModel.words(for: error)))")
            }
        }
        if let last = imported.last {
            tree.open(last.id)
        }
        // Said once, at the end, naming each file that did not come in. With
        // PDFs still to come, the end is theirs.
        if pdfs.isEmpty {
            if !files.isEmpty {
                model.lastError = refused.isEmpty ? nil : "Could not import " + refused.joined(separator: "; ")
            }
        } else {
            if refused.isEmpty { model.lastError = nil }
            startImporting(pdfs, into: parent, before: siblingID, alreadyRefused: refused)
        }
        return imported
    }

    @discardableResult
    public func exportActiveNote(to destination: URL) -> Bool {
        guard let note = activeNote else { return false }
        // A map is written as the page it would make, from the library:
        // what is being typed on it is saved first.
        if note.kind == .mindMap { settleMapViews(of: note.id) }
        return model.attempt { try model.store.exportMarkdown(noteId: note.id, destination: destination.path) } != nil
    }

    public func chooseFilesToImport() {
        let panel = NSOpenPanel()
        panel.title = "Import"
        panel.prompt = "Import"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = Self.importExtensions.compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK {
            importFiles(panel.urls)
        }
    }

    public func chooseExportDestination() {
        guard let note = activeNote else { return }
        let panel = NSSavePanel()
        panel.title = "Export as Markdown"
        panel.nameFieldStringValue = "\(note.displayTitle).md"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        if panel.runModal() == .OK, let destination = panel.url {
            exportActiveNote(to: destination)
        }
    }

    // MARK: The quick switcher

    /// What the switcher lists: the most recently changed notes until
    /// something is typed, then the notes that match it.
    public func switcherResults(for query: String) -> [Note] {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            // The core lists notes most recently changed first.
            let notes = (try? model.store.listNotes()) ?? []
            return Array(notes.lazy.filter { !$0.trashed && $0.kind != .notebook }.prefix(20))
        }
        return model.search(query).map(\.note).filter { $0.kind != .notebook }
    }

    // MARK: Actions on the open note

    public func trashActive() {
        if let note = activeNote { model.trash(note.id) }
    }

    public func duplicateActive() {
        guard let note = activeNote, note.kind != .githubBoard else { return }
        // A map is copied as the library has it: every view of it hands
        // over what it holds first, as for an export, so that a title
        // being typed is in the copy.
        if note.kind == .mindMap { settleMapViews(of: note.id) }
        if let copy = model.duplicate(note.id) { tree.open(copy.id) }
    }

    public func toggleFavoriteActive() {
        if let note = activeNote { model.setFavorited(note.id, !note.favorited) }
    }

    public func copyLinkToActive() {
        guard let note = activeNote else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(AppLink(noteID: note.id, blockID: nil).url.absoluteString, forType: .string)
    }
}
