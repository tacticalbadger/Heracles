import AppKit
import Foundation
import HeraclesCore

/// Where a reader is on a board: the top left of what is in view, and how
/// far it is zoomed.
struct BoardPlace: Equatable, Sendable {
    var origin: CGPoint
    var zoom: CGFloat
}

/// Answers the editor of each card on a board, where the answer does not
/// depend on the card: pictures, links, pasted text.
@MainActor
final class CardEditorHost: BlockEditorHost {
    private let services: EditorServices
    /// The note the board is, for a link to one of a card's blocks.
    var noteID: () -> String? = { nil }
    var onTableContext: (TableContext?) -> Void = { _ in }

    init(services: EditorServices) {
        self.services = services
    }

    // A card's own view hears of its changes and its focus.
    func editorDidChange(_ editor: BlockEditorController) {}
    func editorDidFocus(_ editor: BlockEditorController) {}

    func editor(_ editor: BlockEditorController, openLink href: String) {
        services.openLink(href)
    }

    func editor(_ editor: BlockEditorController, storeImage data: Data, mime: String) -> String? {
        services.storeImage(data, mime: mime)
    }

    func editor(_ editor: BlockEditorController, loadImage source: String, completion: @escaping @MainActor (NSImage?) -> Void) {
        services.loadImage(source, completion: completion)
    }

    func editor(_ editor: BlockEditorController, documentFromHTML html: String) -> String? {
        services.document(fromHTML: html)
    }

    func editor(_ editor: BlockEditorController, copyLinkToBlock id: String) {
        if let noteID = noteID() { services.copyLink(toBlock: id, of: noteID) }
    }

    func editor(_ editor: BlockEditorController, tableContextChanged context: TableContext?) {
        // Not now: the editor may be saying so from inside a view update.
        DispatchQueue.main.async { [onTableContext] in onTableContext(context) }
    }
}

/// The app's end of one whiteboard in a pane. It gives the board the note
/// to show, saves what is changed, and answers what the board asks of the
/// app.
///
/// The rules are a page's (`EditorCoordinator`): the document lives in the
/// core, the board holds a working copy, a change is saved a third of a
/// second after the last one, and the copy is replaced when someone else
/// saves the note, unless this one has changes of its own not yet saved.
@MainActor
final class WhiteboardCoordinator: NSObject, WhiteboardHost, Flushable {
    let board = WhiteboardController()
    /// Passed with every save, and compared against the change feed, so
    /// this board never reloads because of its own changes.
    let coordinatorID = UUID().uuidString
    /// Called when the board, or a card on it, takes the keyboard.
    var onFocus: (() -> Void)?
    /// Called to open a note a link on the board names.
    var onOpen: ((_ noteID: String, _ beside: Bool) -> Void)?
    /// Where the reader was on a board, and somewhere to keep it.
    var placeFor: (String) -> BoardPlace? = { _ in nil }
    var keepPlace: (String, BoardPlace) -> Void = { _, _ in }
    var onTableContext: (TableContext?) -> Void = { _ in } {
        didSet { cards.onTableContext = onTableContext }
    }

    private let model: AppModel
    private let cards: CardEditorHost
    private var shown: (noteID: String, editable: Bool, revision: Int64)?
    private var isDirty = false
    private var pendingSave: Task<Void, Never>?
    private var lastWrite: Task<Void, Never>?
    /// How long changes must pause before the board is saved.
    private static let saveDelay: Duration = .milliseconds(300)

    init(model: AppModel) {
        self.model = model
        cards = CardEditorHost(services: EditorServices(model: model))
        super.init()
        board.host = self
        cards.noteID = { [weak self] in self?.shown?.noteID }
        model.register(self)
        // A picture on a card whose file had not come from the library
        // folder yet is asked for again when one comes, as on a page.
        model.whenFilesArrive { [weak self] in
            guard let self else { return false }
            board.lookAgainForMissingPictures()
            return true
        }
    }

    var shownNoteID: String? { shown?.noteID }

    /// Show a board, or catch up with a save someone else made to the one
    /// already showing.
    func show(noteID: String, editable: Bool, change: DocumentChange?) {
        if let shown, shown.noteID == noteID {
            if shown.editable != editable {
                board.isEditable = editable
                self.shown?.editable = editable
            }
            let isNewer = (change?.revision ?? 0) > shown.revision
            guard isNewer, change?.origin != coordinatorID else { return }
            // What is being changed here is not dropped for a copy saved
            // elsewhere. It is saved in a moment, and the other then
            // follows this one.
            guard !isDirty else { return }
            guard let document = model.document(for: noteID) else { return }
            // The same board, changed elsewhere: the reader stays where
            // they are, and a card being typed in keeps its caret.
            board.refresh(json: document.content)
            self.shown?.revision = document.revision
            return
        }
        // Another board. What was changed on the one before is saved, and
        // where the reader was on it is kept.
        if let shown {
            keepPlace(shown.noteID, BoardPlace(origin: board.place.origin, zoom: board.place.zoom))
        }
        saveAfterUpdate()
        guard let document = model.document(for: noteID) else { return }
        board.isEditable = editable
        board.noteID = noteID
        board.load(json: document.content)
        shown = (noteID, editable, document.revision)
        if let place = placeFor(noteID) { board.restore(origin: place.origin, zoom: place.zoom) }
    }

    /// The pane is going away: keep where the reader was.
    func leave() {
        if let shown { keepPlace(shown.noteID, BoardPlace(origin: board.place.origin, zoom: board.place.zoom)) }
        saveAfterUpdate()
    }

    /// The library changed: a note a link names may have another name.
    func libraryChanged() {
        board.refreshLinks()
    }

    // MARK: Saving

    /// Save now what the board is holding, if anything.
    func save() {
        pendingSave?.cancel()
        pendingSave = nil
        guard isDirty, let shown else { return }
        isDirty = false
        guard let saved = model.saveDocument(shown.noteID, content: board.json, origin: coordinatorID, basedOn: shown.revision) else {
            // Not saved: what is held is tried again at the next save, and
            // still says it was made from the revision it was. The latest
            // revision may be another Mac's, which this has never shown.
            isDirty = true
            return
        }
        self.shown?.revision = saved.revision
    }

    /// Save what the board is holding once the view update in progress is
    /// over. For leaving a board, and for its pane going away.
    func saveAfterUpdate() {
        pendingSave?.cancel()
        pendingSave = nil
        guard isDirty, let shown else { return }
        isDirty = false
        let content = board.json
        lastWrite = Task { [model, coordinatorID] in
            model.saveDocument(shown.noteID, content: content, origin: coordinatorID, basedOn: shown.revision)
        }
    }

    /// Save, and wait for any save still on its way. The app's quit
    /// sequence waits on this.
    func flush() async {
        save()
        await lastWrite?.value
    }

    // MARK: What the board asks of the app

    func whiteboardDidChange(_ board: WhiteboardController) {
        isDirty = true
        pendingSave?.cancel()
        // Held strongly: a save that is waiting is made even when the pane
        // has gone in the meantime, as when a window is closed a moment
        // after a change. Saving, or cancelling, lets go again.
        pendingSave = Task { [self] in
            try? await Task.sleep(for: Self.saveDelay)
            guard !Task.isCancelled else { return }
            save()
        }
    }

    /// Before anything is done in this view of the board, every other
    /// view of it hands over what it holds, and this one reads that. One
    /// person works in one view at a time, so no view ever changes a board
    /// that lacks what another has not yet saved: without this, two views
    /// changed within a third of a second of each other would each save a
    /// board without the other's change, and the later would win.
    func whiteboardWillBeUsed(_ board: WhiteboardController) {
        guard let shown else { return }
        var handedOver = false
        for other in model.editors(WhiteboardCoordinator.self) where other !== self && other.shown?.noteID == shown.noteID && other.isDirty {
            other.save()
            handedOver = true
        }
        guard handedOver, !isDirty, let document = model.document(for: shown.noteID), document.revision > shown.revision else { return }
        self.board.refresh(json: document.content)
        self.shown?.revision = document.revision
    }

    func whiteboardDidFocus(_ board: WhiteboardController) {
        onFocus?()
    }

    func whiteboard(_ board: WhiteboardController, titleAndIconOf noteID: String) -> (title: String, icon: String?, symbol: String)? {
        model.library.note(noteID).map { ($0.displayTitle, $0.icon, $0.symbol) }
    }

    func whiteboard(_ board: WhiteboardController, open noteID: String, beside: Bool) {
        onOpen?(noteID, beside)
    }

    var editorHost: BlockEditorHost? { cards }
}
