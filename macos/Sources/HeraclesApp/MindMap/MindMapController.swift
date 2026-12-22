import AppKit
import Observation

/// What a map asks of the app around it.
@MainActor
protocol MindMapHost: AnyObject {
    /// The map changed. Time to save it.
    func mindMapDidChange(_ map: MindMapController)
    func mindMapDidFocus(_ map: MindMapController)
    /// The map is about to be worked on: it took the keyboard, its window
    /// did, or it is about to be changed. The time for every other view of
    /// it to hand over what it holds, and for this one to read that. Asked
    /// at every change, a keystroke among them, so it is to cost nothing
    /// when no other view holds anything.
    func mindMapWillBeUsed(_ map: MindMapController)
    /// What to show for a topic that stands for a note. `nil` for a note that is gone.
    func mindMap(_ map: MindMapController, titleAndIconOf noteID: String) -> (title: String, icon: String?, symbol: String)?
    func mindMap(_ map: MindMapController, open href: String, beside: Bool)
    /// The centre was given its first title, which a new map's note takes as its name.
    func mindMap(_ map: MindMapController, centreWasFirstTitled title: String)
    /// The core's `mind_map_from_text`.
    func mindMap(_ map: MindMapController, topicsOfText text: String) -> String?
    /// The core's `mind_map_from_document("", …)`.
    func mindMap(_ map: MindMapController, topicsOfBlocks document: String) -> String?
    /// The core's `document_from_mind_map(…, 0)`.
    func mindMap(_ map: MindMapController, blocksOfTopics document: String) -> String?
    /// What a note's editor is given: pictures, links, pasted HTML.
    var editorHost: BlockEditorHost? { get }
}

extension MindMapHost {
    func mindMapWillBeUsed(_ map: MindMapController) {}
    func mindMap(_ map: MindMapController, titleAndIconOf noteID: String) -> (title: String, icon: String?, symbol: String)? { nil }
    func mindMap(_ map: MindMapController, open href: String, beside: Bool) {}
    func mindMap(_ map: MindMapController, centreWasFirstTitled title: String) {}
    func mindMap(_ map: MindMapController, topicsOfText text: String) -> String? { nil }
    func mindMap(_ map: MindMapController, topicsOfBlocks document: String) -> String? { nil }
    func mindMap(_ map: MindMapController, blocksOfTopics document: String) -> String? { nil }
    var editorHost: BlockEditorHost? { nil }
}

/// Everything that can be asked of a map: by a key, a menu, the bar or the
/// slash menu. The commands are made to work by the tasks that build them.
enum MapCommand: Equatable, Sendable {
    case addChild, addSibling, addSiblingAbove, addParent, editTitle
    case delete, deleteTopicOnly, selectAll, duplicate, copy, cut, paste, undo, redo
    case moveUp, moveDown
    case relationship, boundary, summary
    case checkbox, marker, label, link, picture, note
    case color(BoardColor?), shape(MapStructure?), look(MapLookName)
    case fold, foldAll, unfoldAll, showBranchOnly, showWholeMap
    case outline(Bool), find
    case zoomIn, zoomOut, actualSize, zoomToFit
    case exportPDF, exportPNG, exportOPML
}

/// A mind map in a pane: the map, what is selected on it, the steps to
/// undo, where every topic is, and the views that show them.
///
/// The document is the truth. Everything that changes the map is done to
/// the document first, as one step that can be undone, and the map is then
/// laid out again from it and drawn. The canvas draws every topic itself
/// from the layout, and keeps no view for one.
@MainActor
@Observable
final class MindMapController: NSObject {
    /// Pan, zoom and the endless canvas.
    @ObservationIgnored let viewport: CanvasViewport
    /// The view to put in a pane.
    var scrollView: NSScrollView { viewport.scrollView }
    @ObservationIgnored let canvas: MindMapCanvasView
    /// Over the canvas and not magnified with it: where a slash menu and
    /// the panels are shown.
    @ObservationIgnored let floatingView = BoardFloatingView()
    @ObservationIgnored let measurer = TopicMeasurer()
    @ObservationIgnored weak var host: MindMapHost? {
        // Pictures wanted before there was anyone to ask are asked for now.
        didSet { if host !== oldValue { askForMissingPictures() } }
    }
    /// The note this map is, so that it is not linked to from itself.
    @ObservationIgnored var noteID: String?
    /// False for a map in the trash, which is shown and cannot be changed.
    var isEditable = true {
        // Ended while the map can still be changed, so that a topic just
        // made and left empty is taken away as it always is.
        willSet {
            if !newValue {
                endTyping()
                closeNote()
                closeMenu()
                closePanel()
            }
        }
    }
    /// The clipboard that Copy, Cut and Paste use: the system's, unless a
    /// test says otherwise.
    @ObservationIgnored var pasteboard = NSPasteboard.general
    /// How many times what is on the clipboard has been pasted floating,
    /// and the clipboard's count of changes then, so that each paste of
    /// the same copy lands a little further on (`MindMapController+Outside.swift`).
    @ObservationIgnored var floatingPastes = 0
    @ObservationIgnored var pastedChange = -1
    @ObservationIgnored let newID: () -> String

    private(set) var document: MindMapDocument
    private(set) var layout = MapLayout()
    /// Topics, boundaries and relationships: only what the map holds and
    /// shows, by the rule at `select`.
    private(set) var selection: Set<String> = []
    /// The selection in the order it was made: what stays selected keeps
    /// its place, and what is added comes after, in reading order. A
    /// relationship between two goes from the one selected first.
    @ObservationIgnored private var selectionOrder: [String] = []
    /// The topic under the pointer, whose fold dot shows while it is.
    var hovered: String? {
        // Only the two topics are drawn again: on a large map, drawing the
        // whole canvas would lay every title out again for nothing.
        didSet { if hovered != oldValue { redraw(topics: [oldValue, hovered].compactMap { $0 }) } }
    }
    private(set) var zoom: CGFloat = 1

    // MARK: The mouse (`MindMapController+Pointer.swift`)

    /// What the press of the mouse in hand has begun.
    @ObservationIgnored var press: MapPress = .none
    /// What a drag in hand would do if let go now, for the canvas to draw.
    var drop: MapDrop? {
        didSet { if drop != oldValue { redraw(drop: oldValue, drop) } }
    }
    /// The box of a drag on empty canvas.
    var selectionBox: CGRect? {
        didSet { if selectionBox != oldValue { redraw(rects: [oldValue, selectionBox].compactMap { $0?.insetBy(dx: -onMap(2), dy: -onMap(2)) }) } }
    }
    /// A press on a topic begins a relationship to another, in place of
    /// selecting: set by the Relationship command, and over at the next
    /// letting go.
    var isDrawingRelationship = false {
        didSet {
            guard isDrawingRelationship != oldValue else { return }
            // The pointer says so: a crosshair while it lasts.
            canvas.window?.invalidateCursorRects(for: canvas)
        }
    }
    /// Where the relationship being drawn ends: the pointer.
    var relationshipEnd: CGPoint? {
        didSet { if relationshipEnd != oldValue { redrawRelationshipLine(from: oldValue, to: relationshipEnd) } }
    }

    // MARK: Typing (`MindMapController+Typing.swift`)

    /// The topic, boundary or relationship whose title has the caret.
    var typing: String?
    /// The one text view a title is typed in, moved to the title with the caret.
    @ObservationIgnored let textView = TopicTextView.make()
    /// The text view's own history, for the typing in one title. Emptied
    /// each time the caret arrives.
    @ObservationIgnored let typingUndoManager = UndoManager()
    /// The topic with the caret was made for it, by a key or a command.
    @ObservationIgnored var typingIsNew = false
    /// The step that made the new topic is the one `beginStep` kept, and
    /// is still the last step: the topic and its first title are one.
    @ObservationIgnored var typingOwnsStep = false
    /// The map, and the title, as they were when the caret arrived or the
    /// typing was last made a step: what a step of the typing goes back to.
    @ObservationIgnored var typingBefore: MindMapDocument?
    @ObservationIgnored var typingStart: [JSONValue] = []
    /// Where along its curve the words of the relationship with the caret
    /// are typed: the place they had when the caret arrived, kept until it
    /// leaves, so that the text view does not jump from under the caret as
    /// the words grow.
    @ObservationIgnored var typingWordsPlace: CGFloat?
    /// The caret was put in a fresh map's centre before the canvas was in a
    /// window, and takes the keyboard when it is.
    @ObservationIgnored var caretWaitsForWindow = false
    /// What an input method is composing in the title was kept over another
    /// view's title once, and has not changed since: left as it is, it
    /// gives way to the next, so that two compositions at rest in two views
    /// cannot write over each other for ever.
    @ObservationIgnored var compositionWasKept = false
    /// The typing is being ended because its title no longer shows, which
    /// can lay the map out again: it is not ended twice.
    @ObservationIgnored var isEndingUnseenTyping = false
    /// The one character just typed, for the marks typed as Markdown.
    @ObservationIgnored var typedCharacter: String?
    /// A keystroke's title is being put in the map: the text view holds it
    /// already, and is not styled again.
    @ObservationIgnored var isSyncingTitle = false
    /// The centre has been given a title once, and the host told so.
    @ObservationIgnored var centreWasTitled = false
    /// The text view gave the keyboard to something else, which keeps it.
    @ObservationIgnored var isLosingKeyboard = false
    /// Space is held: a drag moves the canvas.
    @ObservationIgnored var isSpaceDown = false

    // MARK: The menu and the panels (`MindMapController+Menu.swift`)

    /// The menu opened with `/`, while it is open.
    @ObservationIgnored var menu: MapMenuState?
    /// The menu's rows, in `floatingView`, at their own size whatever the zoom.
    @ObservationIgnored let menuView = SlashMenuView()
    /// Shows a panel beside a rectangle of a view: a popover, which goes
    /// away at a click anywhere else. Tests put their own in its place.
    @ObservationIgnored var showPanel: (NSViewController, NSRect, NSView) -> Void = { _, _, _ in }
    @ObservationIgnored var popover: NSPopover?
    /// The topics the panel that is open acts on, fixed when it opened:
    /// what it hands over never goes to another selection. `nil` with no
    /// panel open.
    @ObservationIgnored var panelTargets: Set<String>?
    /// A topic just made and still empty, kept with its step open while its
    /// panel is: given something, it stays; given nothing, it goes.
    @ObservationIgnored var panelTopic: String?
    /// A panel's own choice is going into the map: it lands before the
    /// panel closes, and is not what settles it.
    @ObservationIgnored var isApplyingPanel = false
    /// Where the emoji chosen lately and the skin tone are kept, and the
    /// emoji there are: the app's own, unless a test says otherwise.
    @ObservationIgnored var emojiMemory = EmojiMemory.standard
    @ObservationIgnored var emojiCatalog = EmojiCatalog.system
    /// Asks for a picture file and hands over what was chosen, or `nil`.
    /// An open panel, unless a test says otherwise.
    @ObservationIgnored var choosePictureFile: (@escaping @MainActor (URL?) -> Void) -> Void = { _ in }

    // MARK: A topic's note (`MindMapController+Note.swift`)

    /// The note open in its sheet, while one is. Set only through
    /// `setNoteSheet`, by opening and closing a note.
    @ObservationIgnored private(set) var noteSheet: TopicNoteSheet?
    /// The map, and the note, as they were when the sheet opened or another
    /// window's map was last read in: what a step of the note goes back to.
    @ObservationIgnored var noteBefore: MindMapDocument?
    @ObservationIgnored var noteStart: [JSONValue] = []
    /// What an input method is composing in the note was kept over another
    /// view's note once, and has not changed since: as for a title.
    @ObservationIgnored var noteCompositionWasKept = false
    /// A topic just made and still empty, kept with its step open while its
    /// note is: given a note, it stays; given nothing, it goes.
    @ObservationIgnored var noteTopic: String?
    /// Whether the topic of the note open has gone out of sight is to be
    /// asked once the scroll or zoom in hand is over.
    @ObservationIgnored var isNoteSightCheckDue = false
    /// Watches where the keyboard is in the note's window while it is open.
    @ObservationIgnored var noteKeyboardWatch: NSKeyValueObservation?

    // MARK: Ways of looking (`MindMapController+Views.swift`)

    /// Which view shows the map, the branch shown alone, and what Find
    /// marks. None of it is in the document.
    var viewState = MapViewState()
    /// The bar's field for Find in Mind Map, which the bar shows while finding.
    @ObservationIgnored let findField = MapFindField()
    /// Shown over the pane while a branch is shown alone.
    @ObservationIgnored let wholeMapButton = WholeMapButton()

    /// The map as it was when it was last laid out: where a topic taken
    /// away since then hung, so that its nearest ancestor that shows can be
    /// selected in its place.
    @ObservationIgnored private var laidOut: MindMapDocument?
    @ObservationIgnored private var history = History<MindMapDocument>()
    /// The last step kept is one `beginStep` kept, and nothing has been
    /// kept or undone since.
    @ObservationIgnored private var hasBegunStep = false
    /// Each topic's box from the pass that laid the map out, so that what
    /// is drawn and what is clicked are exactly what was laid out.
    @ObservationIgnored private var boxes: [String: TopicBox] = [:]
    /// Pictures that have come, by their source, and those asked for.
    @ObservationIgnored private var pictures: [String: NSImage] = [:]
    @ObservationIgnored private var askedForPictures = Set<String>()
    /// The images of the note and link signs, kept once made
    /// (`MindMapCanvasView+Drawing.swift`).
    @ObservationIgnored let signImages = MapSignImages()
    /// An editor that is never shown, for asking the app what editors ask
    /// it: to load a picture.
    @ObservationIgnored lazy var askingEditor = BlockEditorController(setting: .card)

    static let zoomRange = CanvasViewport.zoomRange
    static let zoomStep = CanvasViewport.zoomStep

    init(ids: @escaping () -> String = MindMapDocument.randomID) {
        newID = ids
        document = MindMapDocument(newID: ids)
        let canvas = MindMapCanvasView()
        self.canvas = canvas
        viewport = CanvasViewport(canvas: canvas)
        super.init()
        canvas.controller = self
        textView.owner = self
        textView.delegate = self
        textView.isHidden = true
        canvas.addSubview(textView)
        floatingView.frame = scrollView.bounds
        scrollView.addSubview(floatingView)
        setUpMenuAndPanels()
        setUpViews()

        measurer.noteNamed = { [weak self] noteID in
            guard let self, let note = host?.mindMap(self, titleAndIconOf: noteID) else { return nil }
            return (note.title, note.icon)
        }
        viewport.contentBounds = { [weak self] in self?.layout.bounds }
        viewport.zoomChanged = { [weak self] scale in
            self?.zoom = scale
            self?.canvas.needsDisplay = true
            self?.placeMenu()
        }
        // The menu follows its topic as the map is scrolled, and goes
        // when the topic goes out of sight.
        viewport.moved = { [weak self] in
            self?.menuFollowsScroll()
            self?.noteFollowsScroll()
        }
        viewport.resized = { [weak self] in
            guard let self else { return }
            // A scroll view lays out only the views it knows as its own.
            if floatingView.frame != scrollView.bounds { floatingView.frame = scrollView.bounds }
            // The outline is as wide as its pane.
            paneWidthMayHaveChanged()
        }
        relayout()
    }

    /// For `openNote` and `finishNote` alone, which open and close the
    /// sheet with everything that goes with it: nothing else sets it.
    func setNoteSheet(_ sheet: TopicNoteSheet?) {
        noteSheet = sheet
    }

    // MARK: The document

    /// Show a stored map. False when the text is not one, and then the map
    /// that was showing stays. The steps to undo are forgotten: they were
    /// steps of what was showing before.
    @discardableResult
    func load(json: String) -> Bool {
        guard let loaded = MindMapDocument(json: json, newID: newID) else { return false }
        // Another map, or the same one read again: what was typed is in
        // the map that is going, which has been saved with it.
        stopTyping()
        dropNote()
        closeMenu()
        // A panel was for a topic of the map that is going.
        closePanel()
        document = loaded
        history.clear()
        hasBegunStep = false
        // Another map opens as a map, whole, with nothing found.
        resetViews()
        centreWasTitled = loaded.topics[loaded.rootID].map { !$0.title.isEmpty } ?? false
        // Another map: nothing of the one before says where its topics hung.
        laidOut = nil
        // Laying it out leaves selected only what this map holds and shows.
        relayout()
        viewport.placeFresh()
        return true
    }

    /// Show the same map as it now is, after someone else changed it:
    /// another window, or another pane of this one. The reader stays where
    /// they are. The steps to undo are forgotten: a step kept from before
    /// would write over the other's work.
    ///
    /// A view reads another's map only when it has nothing unsaved, so what
    /// theirs holds of a title being typed here, or of a note open here, is
    /// the later of the two and is shown. Only what is in the text and not
    /// yet in this view's map, a keystroke on its way, is kept over it.
    @discardableResult
    func refresh(json: String) -> Bool {
        guard var loaded = MindMapDocument(json: json, newID: newID) else { return false }
        guard loaded != document else { return true }
        // Asked of this view's own map, before theirs takes its place.
        let titleOnItsWay = isTitleOnItsWay
        let noteOnItsWay = isNoteOnItsWay
        // A topic just made here, with the caret in it and nothing given
        // it yet, is in no save, so their map has not got it. It is made
        // again in theirs, where it was, with its step begun again: it and
        // its first title are still one step, and left empty it still goes.
        let theirs = loaded
        var carried = false
        if let id = typing, typingIsNew, isEditable, document.topics[id]?.hasNothing == true, loaded.topics[id] == nil {
            carried = loaded.adopt(id, from: document)
            // Theirs with it is this view's own map: nothing was changed.
            if carried, loaded == document { return true }
        }
        closeMenu()
        document = loaded
        history.clear()
        hasBegunStep = false
        if carried {
            history.record(theirs)
            hasBegunStep = true
        }
        // The steps were forgotten: a topic held for its panel is no
        // longer the last step, and is not settled by one. The panel closes.
        panelTopic = nil
        closePanel()
        // Laying the map out leaves selected only what it now holds and shows.
        if typing != nil {
            typingWasRefreshed(onItsWay: titleOnItsWay, carried: carried)
        } else {
            relayout()
        }
        // An open note stays, with its caret, unless its topic has gone.
        noteWasRefreshed(onItsWay: noteOnItsWay)
        return true
    }

    /// The document to store.
    var json: String { document.json }

    // MARK: Handing over

    /// Before this view changes the map, every other view of it hands over
    /// what it holds and this one reads that, so that no view ever changes
    /// a map that lacks what another has not yet saved.
    ///
    /// This is the one call for it. Everything that changes the document
    /// begins with it: `change`, `changeQuietly`, `beginStep`,
    /// `changeWithinStep`, `changeWithoutStep`, `revertStep`, `undo` and
    /// `redo`, and nothing else sets the document but reading a map in. So
    /// a new way to change the map cannot forget it. What reads the
    /// selection or the layout before it changes the map, a command, a
    /// press, a key, a letter typed, calls it first of all too, so that
    /// another view's map is read in before anything is worked out from
    /// this one. It costs the host a look when no other view holds anything.
    func othersHandOver() {
        host?.mindMapWillBeUsed(self)
    }

    /// Change the map, as one step. Recorded so that it can be undone, laid
    /// out again, and the host told. A change that changes nothing is no
    /// step.
    func change(_ work: (inout MindMapDocument) -> Void) {
        guard isEditable else { return }
        othersHandOver()
        closeNote()
        settlePanel()
        if typing != nil, typingOwnsStep, changeUnderNewTopic(work) { return }
        // What was typed so far is a step before this one, so that undoing
        // this leaves the typing.
        commitTyping()
        let before = document
        work(&document)
        guard document != before else { return }
        history.record(before)
        hasBegunStep = false
        // Typing goes on from the map as it now is.
        if typing != nil { typingBefore = document }
        afterChange()
    }

    /// A change made while the caret is in a topic just made, whose step
    /// is still the last: the change is made a step of its own before that
    /// one, so that the topic and its title stay one step, undone first,
    /// and a topic left empty can still be taken away with no trace.
    /// False when that step is not there to work under.
    ///
    /// `work` runs twice: once on the map without the new topic, and once
    /// on the map as it is. So it must not make an id inside itself, which
    /// would make two different ones: ids are made before the call.
    private func changeUnderNewTopic(_ work: (inout MindMapDocument) -> Void) -> Bool {
        guard hasBegunStep, let bare = history.undo(from: document) else { return false }
        history.forgetRedo()
        var changedBare = bare
        work(&changedBare)
        let before = document
        work(&document)
        if changedBare != bare { history.record(bare) }
        history.record(changedBare)
        hasBegunStep = true
        if document != before { afterChange() }
        return true
    }

    /// The map was changed. Make everything else match, and say so. Laying
    /// it out leaves selected only what it still holds and shows.
    private func afterChange() {
        closePanelIfItsTopicsAreGone()
        relayout()
        host?.mindMapDidChange(self)
    }

    /// Change the map with no step and without telling the host: what a
    /// way of looking needs of it, such as unfolding what hides a topic
    /// found. It is saved with the next change that is one, and that
    /// change's step begins from the map as it is now, so that undoing it
    /// does not fold anything again.
    func changeQuietly(_ work: (inout MindMapDocument) -> Void) {
        othersHandOver()
        let before = document
        work(&document)
        guard document != before else { return }
        relayout()
    }

    /// Keep the map as it is, for a change that is made in many small
    /// parts: a drag. `forgetStep` throws it away if nothing came of it.
    func beginStep() {
        guard isEditable else { return }
        othersHandOver()
        closeNote()
        settlePanel()
        history.record(document)
        hasBegunStep = true
    }

    /// Only a step `beginStep` kept is thrown away: one that kept nothing
    /// must not take an earlier, real step with it.
    func forgetStep() {
        guard hasBegunStep else { return }
        hasBegunStep = false
        history.forgetLast()
    }

    /// Change the map without a step of its own: part of a change whose
    /// step was begun already.
    func changeWithinStep(_ work: (inout MindMapDocument) -> Void) {
        guard isEditable else { return }
        othersHandOver()
        let before = document
        work(&document)
        if document != before { afterChange() }
    }

    /// Change the map with no step at all: a title as it is typed, which
    /// becomes one step when the typing ends. What had been undone can no
    /// longer be redone.
    func changeWithoutStep(_ work: (inout MindMapDocument) -> Void) {
        guard isEditable else { return }
        othersHandOver()
        let before = document
        work(&document)
        guard document != before else { return }
        history.forgetRedo()
        afterChange()
    }

    /// Keep the map as it was before changes made without a step.
    func recordStep(_ before: MindMapDocument) {
        guard isEditable, before != document else { return }
        history.record(before)
        hasBegunStep = false
    }

    /// The step `beginStep` kept stands as it is: nothing more is part of it.
    func endStep() {
        hasBegunStep = false
    }

    /// Throw away the step `beginStep` kept and put the map back exactly as
    /// it was then. False when the last step is not one `beginStep` kept.
    @discardableResult
    func revertStep() -> Bool {
        guard isEditable else { return false }
        // Reading another view's map in forgets the steps, this one too:
        // there is then nothing here to go back to.
        othersHandOver()
        guard hasBegunStep, let before = history.undo(from: document) else { return false }
        history.forgetRedo()
        hasBegunStep = false
        document = before
        afterChange()
        return true
    }

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }
    /// A step `beginStep` kept is still the last, with nothing kept or
    /// undone since.
    var isStepBegun: Bool { hasBegunStep }

    func undo() {
        guard isEditable else { return }
        // An undo is something done to the map, in a title and in a note
        // too: every other view hands over first.
        othersHandOver()
        // With a note open, its own history first, whatever the route; with
        // nothing of its own left, the note closes, keeping what is left of
        // it, and the map's step before is undone. A topic just made and
        // given nothing is taken away by that closing, which is the undoing.
        if let sheet = noteSheet {
            if sheet.editor.canUndo {
                sheet.editor.undo()
                return
            }
            if closeNote() { return }
        }
        // A topic held for its panel goes first, leaving nothing on either
        // history, and then the step before it is undone.
        settlePanel()
        // With the caret in a title, its own history first, whatever the
        // route: one rule for Command-Z, the Edit menu and the bar.
        if typing != nil {
            undoInTitle()
            return
        }
        guard let before = history.undo(from: document) else { return }
        hasBegunStep = false
        document = before
        afterChange()
    }

    func redo() {
        guard isEditable else { return }
        othersHandOver()
        if let sheet = noteSheet {
            if sheet.editor.canRedo {
                sheet.editor.redo()
                return
            }
            closeNote()
        }
        settlePanel()
        if typing != nil {
            redoInTitle()
            return
        }
        guard let after = history.redo(from: document) else { return }
        hasBegunStep = false
        document = after
        afterChange()
    }

    // MARK: Selection

    // Selected means selected and shown. A topic folded out of sight, left
    // out of a branch shown alone or taken away is not selected: its
    // nearest ancestor that shows is, in its place. A boundary that is not
    // drawn and a relationship without both ends showing are not selected.
    // So no key and no command acts on what cannot be seen. The rule is
    // `shown(_:)`, and it is kept in two places only: `select`, which
    // everything that selects goes through, and `keepSelectionShown`, which
    // every layout ends with.

    /// Whether the map holds a topic, a boundary or a relationship by this id.
    func isInDocument(_ id: String) -> Bool {
        document.topics[id] != nil || document.boundaries.contains { $0.id == id }
            || document.relations.contains { $0.id == id }
    }

    /// Whether the map holds this and shows it as it is laid out: a topic
    /// with a frame, a boundary that is drawn, a relationship both of whose
    /// ends show. The outline shows topics and nothing else.
    private func shows(_ id: String) -> Bool {
        if document.topics[id] != nil { return layout.frames[id] != nil }
        guard !layout.isOutline else { return false }
        if layout.boundaries[id] != nil { return document.boundaries.contains { $0.id == id } }
        return document.relations.contains { $0.id == id && layout.frames[$0.from] != nil && layout.frames[$0.to] != nil }
    }

    /// What selecting `ids` selects: each that shows, and in place of each
    /// topic that does not, its nearest ancestor that does, once however
    /// many of its hidden descendants were named. A topic the map no longer
    /// holds is looked for in `former`, the map as it was, for where it
    /// hung. What has no ancestor showing is left out, and so is a boundary
    /// or a relationship that does not show.
    private func shown(_ ids: Set<String>, formerly former: MindMapDocument? = nil) -> Set<String> {
        var kept = Set<String>()
        for id in ids {
            if shows(id) {
                kept.insert(id)
                continue
            }
            let above: [String]
            if document.topics[id] != nil {
                above = document.ancestors(of: id)
            } else if let former, former.topics[id] != nil {
                above = former.ancestors(of: id)
            } else {
                continue
            }
            if let showing = above.first(where: { document.topics[$0] != nil && layout.frames[$0] != nil }) {
                kept.insert(showing)
            }
        }
        return kept
    }

    /// After every layout: what was selected and no longer shows gives its
    /// place to what does. A change, an undo, another view's map read in, a
    /// fold, the outline and a branch shown alone all come through here.
    private func keepSelectionShown() {
        let kept = shown(selection, formerly: laidOut)
        laidOut = document
        if kept != selection { select(kept) }
    }

    /// Select these, as far as the map holds and shows them.
    func select(_ ids: Set<String>) {
        let present = shown(ids)
        guard present != selection else { return }
        // The menu was for what was selected.
        closeMenu()
        var changed = present.symmetricDifference(selection)
        // The ＋ shows only beside a topic selected alone, which may stay
        // selected while it comes or goes.
        if selection.count == 1 { changed.formUnion(selection) }
        if present.count == 1 { changed.formUnion(present) }
        selectionOrder = inReadingOrder(present, after: selectionOrder)
        selection = present
        // What was and what is selected, and nothing else, is drawn again,
        // unless there is so much of it that the whole canvas is as cheap.
        if changed.count <= 64 {
            redraw(rects: changed.compactMap(displayRect))
        } else {
            canvas.needsDisplay = true
        }
    }

    /// What is selected, in the order it was selected.
    var selectionInOrder: [String] {
        inReadingOrder(selection, after: selectionOrder)
    }

    /// `ids` with those in `earlier` first, as they are there, and the rest
    /// after them in the order the map is read in.
    private func inReadingOrder(_ ids: Set<String>, after earlier: [String]) -> [String] {
        let kept = earlier.filter(ids.contains)
        let rest = ids.subtracting(kept)
        guard !rest.isEmpty else { return kept }
        var place: [String: Int] = [:]
        for (at, id) in layout.order.enumerated() where rest.contains(id) { place[id] = at }
        return kept + rest.sorted { (place[$0] ?? .max, $0) < (place[$1] ?? .max, $1) }
    }

    // MARK: Drawing again

    /// What a selection outline, a fold dot and the ＋ reach beyond a
    /// topic's frame, as the canvas draws them.
    static let displayReach: CGFloat = 48

    /// Where something drawn for a topic, a boundary or a relationship
    /// lies, with its outline, its fold dot, its ＋ and its words.
    func displayRect(of id: String) -> CGRect? {
        if let frame = layout.frames[id] { return frame.insetBy(dx: -Self.displayReach, dy: -Self.displayReach) }
        if let rect = layout.boundaries[id] { return rect.insetBy(dx: -4, dy: -4) }
        guard let relation = document.relations.first(where: { $0.id == id }), let curve = layout.curve(of: relation)
        else { return nil }
        // Its arrowhead and its words, which may be wider than it, as far
        // as the canvas looks for them.
        return curve.hull.insetBy(dx: -Self.displayReach - 200, dy: -Self.displayReach)
    }

    func redraw(topics ids: [String]) {
        redraw(rects: ids.compactMap(displayRect))
    }

    func redraw(rects: [CGRect]) {
        for rect in rects { canvas.setNeedsDisplay(rect) }
    }

    // MARK: Layout

    /// A topic's parts, as the map was last laid out. `nil` for one that
    /// does not show.
    func box(of id: String) -> TopicBox? {
        boxes[id]
    }

    /// Lay the map out again from the document, in the view it is shown
    /// in, give the canvas room for it, and draw it. Only topics that
    /// changed are measured again.
    func relayout() {
        let lostBranch = viewsWillLayout()
        let made = makeLayout(root: branch, outlineWidth: isOutline ? outlineWidth : nil)
        layout = made.layout
        boxes = made.boxes
        measurer.keepOnlyBoxesUsedSinceLastTime()
        viewport.fitExtent()
        canvas.needsDisplay = true
        // The text view goes where its title now is, and grows with it.
        if typing != nil { placeTextView(restyling: !isSyncingTitle) }
        // The menu opened with `/` stays under its topic.
        if menu != nil { placeMenu() }
        // So does an open note's sheet.
        placeNoteSheet()
        for source in made.pictures where !askedForPictures.contains(source) { askForPicture(source) }
        keepSelectionShown()
        viewsDidLayout(lostBranch: lostBranch)
        // A title that no longer shows is no longer typed in. Last, for
        // ending it can change the map and lay it out again.
        endTypingOutOfSight()
    }

    /// The map laid out from the document, with the box of every topic
    /// that shows and the source of every picture it shows, without
    /// changing what the pane shows. `root` is the topic shown as the whole map,
    /// the centre when `nil`; with `outlineWidth` it is the outline, each
    /// topic measured as a row given the room its depth leaves.
    func makeLayout(root: String?, outlineWidth: CGFloat?) -> (layout: MapLayout, boxes: [String: TopicBox], pictures: [String]) {
        let document = document
        var boxes: [String: TopicBox] = [:]
        var wanted: [String] = []
        let shown = root ?? document.rootID
        // A relationship's words are measured here, and placed with its way.
        let layout = MapLayout.make(document, root: root, outlineWidth: outlineWidth, words: relationWordsSize) { id in
            guard let topic = document.topics[id] else { return .zero }
            let level = measurer.level(of: id, in: document, outline: outlineWidth != nil)
            var widest: CGFloat?
            if let outlineWidth {
                // Counted from the root shown, or from a floating topic.
                let above = document.ancestors(of: id)
                let depth = id == shown ? 0 : above.firstIndex(of: shown).map { $0 + 1 } ?? above.count
                widest = max(outlineWidth - CGFloat(depth) * MapMetrics.standard.listIndent - 2 * MapLook.named(document.look).style(for: level).padding.width, 40)
            }
            let box = measurer.box(of: topic, level: level, look: document.look, isRoot: id == document.rootID, widest: widest)
            boxes[id] = box
            if let source = TopicMeasurer.pictureSource(of: topic) { wanted.append(source) }
            return box.size
        }
        return (layout, boxes, wanted)
    }

    // MARK: Pictures

    /// A topic's picture, once it has come.
    func picture(of topic: MapTopic) -> NSImage? {
        TopicMeasurer.pictureSource(of: topic).flatMap { pictures[$0] }
    }

    /// Ask for each of these pictures that has not come and was never asked
    /// for: what a layout the pane has not shown needs, such as the whole
    /// map written out while a branch is shown alone. True when any of them
    /// has come by the time this returns, as the library's do at once.
    func askForPictures(_ sources: [String]) -> Bool {
        let missing = sources.filter { pictures[$0] == nil }
        for source in missing { askForPicture(source) }
        return missing.contains { pictures[$0] != nil }
    }

    /// Ask again for each picture that did not come, as when files have
    /// come from the library folder. The map is not read again.
    func lookAgainForMissingPictures() {
        askedForPictures = askedForPictures.filter { pictures[$0] != nil }
        askForMissingPictures()
    }

    private func askForMissingPictures() {
        for id in layout.order {
            guard let topic = document.topics[id], let source = TopicMeasurer.pictureSource(of: topic) else { continue }
            askForPicture(source)
        }
    }

    /// Ask the app for a picture, once. When it comes its size is what the
    /// topic is measured by, and the map is laid out again.
    ///
    /// Asked only once there is someone to ask, so that a map laid out
    /// before it has a host asks again when it has one. A picture that
    /// does not come is not asked for again in this map's life: the app
    /// answers the same for the same source, and asking at every change
    /// would cost a load each time.
    private func askForPicture(_ source: String) {
        guard let editorHost = host?.editorHost, askedForPictures.insert(source).inserted else { return }
        editorHost.editor(askingEditor, loadImage: source) { [weak self] image in
            guard let self, let image else { return }
            pictures[source] = image
            measurer.setPictureSize(image.size, for: source)
            relayout()
        }
    }

    // MARK: The canvas's reach

    /// What can be seen of the map, in the canvas's coordinates.
    var visibleMap: CGRect { viewport.visible }

    /// Scroll so that a point of the map is in the middle of the pane.
    func center(on point: CGPoint) { viewport.center(on: point) }

    /// The canvas was put in a window: its pane is on the screen. A caret
    /// put in a fresh map's centre before then takes the keyboard now.
    func canvasDidMoveToWindow() {
        viewport.canvasDidMoveToWindow()
        guard caretWaitsForWindow, let window = canvas.window else { return }
        caretWaitsForWindow = false
        if typing != nil { window.makeFirstResponder(textView) }
    }

    /// A map just made opens with the caret in its centre: the keyboard
    /// goes there at once, or when the canvas is put in a window.
    func typeInFreshCentre() {
        guard isEditable else { return }
        beginTyping(document.rootID)
        caretWaitsForWindow = typing != nil && canvas.window == nil
    }

    func canvasDidFocus() {
        othersHandOver()
        host?.mindMapDidFocus(self)
    }

    /// The text view a title is typed in took the keyboard: the map is
    /// about to be worked on, as when the canvas takes it.
    func titleDidFocus() {
        othersHandOver()
        host?.mindMapDidFocus(self)
    }

    /// The map's window became the one the keyboard goes to. The map may
    /// have had the keyboard in it all along, so nothing else says that it
    /// is about to be worked on.
    func windowBecameKey() {
        othersHandOver()
    }

    /// Command with the scroll wheel: closer or further, about the place
    /// under the pointer.
    func scrollZoom(by amount: CGFloat, at point: CGPoint) { viewport.scrollZoom(by: amount, at: point) }

    // `perform`, `canPerform` and `keyDown` are in `MindMapController+Keys.swift`,
    // the mouse in `MindMapController+Pointer.swift`, and the clipboard and
    // drops in `MindMapController+Outside.swift`.
}
