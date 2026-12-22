import AppKit
import Foundation
import HeraclesCore

/// What is kept for each map in each window while the app runs, so that
/// a map shown again comes back as it was left: where the reader was in
/// the view shown, its scroll and its zoom; whether that was the outline;
/// and the branch shown alone, if any. Finding is not kept.
struct MapPlaceKept: Equatable, Sendable {
    var place: BoardPlace
    var isOutline = false
    var branch: String?
}

/// The app's end of one mind map in a pane. It gives the map the note to
/// show, saves what is changed, and answers what the map asks of the app.
///
/// Its rules are `WhiteboardCoordinator`'s, rule for rule: the document
/// lives in the core, the map holds a working copy, a change is saved a
/// third of a second after the last one with this coordinator's name on
/// it, the copy is replaced when someone else saves the note unless this
/// one has changes of its own not yet saved, and before anything is done
/// in one view of a map every other view of it hands over what it holds.
/// The two are kept apart and alike on purpose: a rule changed in one is
/// changed in the other. A map goes further than a whiteboard does today
/// in two places, both below: the hand-over is asked for at every change
/// of the map and not only when the keyboard is taken, and a view that has
/// not yet been told of another's save reads it then too.
///
/// What a map adds is the title being typed. It is in the map at every
/// keystroke, so the delayed save saves it without taking the caret out;
/// but whenever this view is done with the map, the typing is ended before
/// the last save, so that a topic just made and left empty is never stored.
/// A letter typed is a change like any other: the map asks for the other
/// views' hand-over at every one, and at an undo in a title or a note, by
/// the one call everything that changes it begins with
/// (`MindMapController.othersHandOver`).
@MainActor
final class MindMapCoordinator: NSObject, MindMapHost, Flushable {
    let map = MindMapController()
    /// Passed with every save, and compared against the change feed, so
    /// this map never reloads because of its own changes.
    let coordinatorID = UUID().uuidString
    /// Called when the map takes the keyboard.
    var onFocus: (() -> Void)?
    /// Called to open a note a link on the map names.
    var onOpen: ((_ noteID: String, _ beside: Bool) -> Void)?
    /// Where the reader was on a map, and somewhere to keep it.
    var placeFor: (String) -> MapPlaceKept? = { _ in nil }
    var keepPlace: (String, MapPlaceKept) -> Void = { _, _ in }

    private let model: AppModel
    private let services: EditorServices
    private let pictures: CardEditorHost
    private var shown: (noteID: String, editable: Bool, revision: Int64)?
    private var isDirty = false
    private var pendingSave: Task<Void, Never>?
    private var lastWrite: Task<Void, Never>?
    private var lastRename: Task<Void, Never>?
    /// How long changes must pause before the map is saved.
    private static let saveDelay: Duration = .milliseconds(300)
    /// The title the core gives a mind map it makes, which the map's first
    /// centre title replaces.
    static let defaultTitle = "New mind map"

    init(model: AppModel) {
        self.model = model
        services = EditorServices(model: model)
        pictures = CardEditorHost(services: services)
        super.init()
        map.host = self
        pictures.noteID = { [weak self] in self?.shown?.noteID }
        model.register(self)
        // A topic's picture whose file had not come from the library folder
        // yet is asked for again when one comes, as on a page.
        model.whenFilesArrive { [weak self] in
            guard let self else { return false }
            map.lookAgainForMissingPictures()
            return true
        }
    }

    var shownNoteID: String? { shown?.noteID }

    /// Show a map, or catch up with a save someone else made to the one
    /// already showing.
    func show(noteID: String, editable: Bool, change: DocumentChange?) {
        if let shown, shown.noteID == noteID {
            if shown.editable != editable {
                // Put in the trash: the typing ends while the map can
                // still be changed, and what it leaves is saved now.
                map.isEditable = editable
                self.shown?.editable = editable
                if !editable { saveAfterUpdate() }
            }
            let isNewer = (change?.revision ?? 0) > shown.revision
            guard isNewer, change?.origin != coordinatorID else { return }
            // What is being changed here is not dropped for a copy saved
            // elsewhere. It is saved in a moment, and the other then
            // follows this one.
            guard !isDirty else { return }
            guard let document = model.document(for: noteID) else { return }
            // The same map, changed elsewhere: the reader stays where they
            // are, and a title being typed in keeps its caret. The revision
            // is kept first: reading the map in can put a keystroke on its
            // way into it, which asks the other views to hand over again,
            // and that must find this revision read already.
            self.shown?.revision = document.revision
            map.refresh(json: document.content)
            return
        }
        // Another map. What was typed and changed on the one before is
        // saved, and where the reader was on it is kept.
        map.closeNote()
        map.endTyping()
        if let shown { keepPlace(shown.noteID, placeNow) }
        saveAfterUpdate()
        guard let document = model.document(for: noteID) else { return }
        map.isEditable = editable
        map.noteID = noteID
        map.load(json: document.content)
        shown = (noteID, editable, document.revision)
        if let kept = placeFor(noteID) {
            // The view first, which the place is a place in.
            map.restoreViews(isOutline: kept.isOutline, branch: kept.branch)
            map.viewport.restore(origin: kept.place.origin, zoom: kept.place.zoom)
        }
    }

    /// The pane is going away: close an open note, end the typing, keep
    /// where the reader was, and save.
    func leave() {
        map.closeNote()
        map.endTyping()
        // A menu or a panel left open would act on a map no longer shown.
        map.closeMenu()
        map.closePanel()
        if let shown { keepPlace(shown.noteID, placeNow) }
        saveAfterUpdate()
    }

    /// Where the reader is now, to keep.
    private var placeNow: MapPlaceKept {
        let place = map.viewport.place
        return MapPlaceKept(place: BoardPlace(origin: place.origin, zoom: place.zoom), isOutline: map.isOutline, branch: map.branch)
    }

    /// The library changed: a note a topic stands for may have another
    /// name. The measurer remembers a box by the note's name and icon too,
    /// so laying out again measures only the topics whose note changed;
    /// a map with no such topic has nothing to do.
    func libraryChanged() {
        guard map.document.topics.values.contains(where: { TopicMeasurer.noteID(of: $0) != nil }) else { return }
        map.relayout()
    }

    // MARK: Saving

    /// Save now what the map is holding, if anything. A title being typed
    /// is saved as it stands, and keeps its caret.
    func save() {
        pendingSave?.cancel()
        pendingSave = nil
        guard isDirty, let shown else { return }
        isDirty = false
        guard let saved = model.saveDocument(shown.noteID, content: map.jsonToSave, origin: coordinatorID, basedOn: shown.revision) else {
            // Not saved: what is held is tried again at the next save, and
            // still says it was made from the revision it was. The latest
            // revision may be another Mac's, which this has never shown.
            isDirty = true
            return
        }
        self.shown?.revision = saved.revision
    }

    /// Save what the map is holding once the view update in progress is
    /// over. For leaving a map, and for its pane going away.
    func saveAfterUpdate() {
        pendingSave?.cancel()
        pendingSave = nil
        guard isDirty, let shown else { return }
        isDirty = false
        let content = map.jsonToSave
        lastWrite = Task { [model, coordinatorID] in
            model.saveDocument(shown.noteID, content: content, origin: coordinatorID, basedOn: shown.revision)
        }
    }

    /// Close an open note, end the typing, save, and wait for any save
    /// still on its way. The app's quit sequence waits on this.
    func flush() async {
        settle()
        await lastWrite?.value
        await lastRename?.value
    }

    /// What `flush` does before it waits: close an open note, end the
    /// typing, and save now. For what reads the map from the library at
    /// once, an export or a conversion, so that what was just typed is in it.
    func settle() {
        map.closeNote()
        map.endTyping()
        save()
    }

    /// Read in what another view of the map saved since this one last read
    /// it, unless this one holds changes of its own, which win.
    func catchUp() {
        guard let shown, !isDirty, let document = model.document(for: shown.noteID), document.revision > shown.revision else { return }
        // The revision first, as in `show`: a hand-over asked for from
        // inside the reading finds it read already.
        self.shown?.revision = document.revision
        map.refresh(json: document.content)
    }

    // MARK: What the map asks of the app

    func mindMapDidChange(_ map: MindMapController) {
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

    /// Before anything is done in this view of the map, every other view
    /// of it hands over what it holds, and this one reads that. One person
    /// works in one view at a time, so no view ever changes a map that
    /// lacks what another has not yet saved: without this, two views
    /// changed within a third of a second of each other would each save a
    /// map without the other's change, and the later would win.
    ///
    /// Each other view first settles what it has open: a note, a panel, and
    /// a new topic held behind either. Settled late, after this view had
    /// changed the map, they would be saved over what was done here.
    ///
    /// Asked at every change of the map, each letter typed among them. With
    /// no other view of the map it is a look through the open editors, and
    /// with none of them holding anything nothing is saved or read.
    func mindMapWillBeUsed(_ map: MindMapController) {
        guard let shown else { return }
        let others = model.editors(MindMapCoordinator.self).filter { $0 !== self && $0.shown?.noteID == shown.noteID }
        for other in others {
            other.map.closeNote()
            other.map.settlePanel()
        }
        var handedOver = false
        for other in others where other.isDirty {
            other.save()
            handedOver = true
        }
        // Another view may also have saved by itself a moment ago, with
        // this one not yet told: the window tells its views of a save
        // after it is made, and a key can come in between. The library's
        // latest revision says so, and is a look in memory.
        let latest = model.documentChange(for: shown.noteID)?.revision ?? 0
        if handedOver || latest > (self.shown?.revision ?? 0) { catchUp() }
    }

    func mindMapDidFocus(_ map: MindMapController) {
        onFocus?()
    }

    /// Asked for every topic that stands for a note at every layout: the
    /// library's answer, which is held in memory.
    func mindMap(_ map: MindMapController, titleAndIconOf noteID: String) -> (title: String, icon: String?, symbol: String)? {
        model.library.note(noteID).map { ($0.displayTitle, $0.icon, $0.symbol) }
    }

    /// A link to a note opens the note, beside this pane with Command; any
    /// other is followed only if it is a web or mail address.
    func mindMap(_ map: MindMapController, open href: String, beside: Bool) {
        if let url = URL(string: href), let link = AppLink(url) {
            onOpen?(link.noteID, beside)
        } else {
            services.openLink(href)
        }
    }

    /// A map made and not yet named takes the name of its centre topic the
    /// first time that is typed. After that the two are separate.
    ///
    /// Renamed once the view update in progress is over, as
    /// `saveAfterUpdate` saves: the typing can end inside one, when the
    /// pane goes away.
    func mindMap(_ map: MindMapController, centreWasFirstTitled title: String) {
        guard let shown, shown.editable else { return }
        let name = title.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let noteID = shown.noteID
        let before = lastRename
        lastRename = Task { [model] in
            await before?.value
            // Still the name a new map has: nobody named it meanwhile.
            guard model.library.note(noteID)?.title == Self.defaultTitle else { return }
            model.rename(noteID, to: name)
        }
    }

    // The core gives an empty answer when it cannot convert.

    func mindMap(_ map: MindMapController, topicsOfText text: String) -> String? {
        let topics = mindMapFromText(text: text)
        return topics.isEmpty ? nil : topics
    }

    func mindMap(_ map: MindMapController, topicsOfBlocks document: String) -> String? {
        let topics = mindMapFromDocument(title: "", content: document)
        return topics.isEmpty ? nil : topics
    }

    func mindMap(_ map: MindMapController, blocksOfTopics document: String) -> String? {
        let blocks = documentFromMindMap(content: document, headingLevels: 0)
        return blocks.isEmpty ? nil : blocks
    }

    var editorHost: BlockEditorHost? { pictures }
}
