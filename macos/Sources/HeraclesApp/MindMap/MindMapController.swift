import AppKit
import Observation

/// What a map asks of the app around it.
@MainActor
protocol MindMapHost: AnyObject {
    /// The map changed. Time to save it.
    func mindMapDidChange(_ map: MindMapController)
    func mindMapDidFocus(_ map: MindMapController)
    /// The map is about to be worked on: it took the keyboard, its window
    /// did, or something is being dropped on it. The time to make sure it
    /// is the newest there is.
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
    var isEditable = true
    /// The clipboard that Copy, Cut and Paste use: the system's, unless a
    /// test says otherwise.
    @ObservationIgnored var pasteboard = NSPasteboard.general
    @ObservationIgnored let newID: () -> String

    private(set) var document: MindMapDocument
    private(set) var layout = MapLayout()
    /// Topics, boundaries and relationships.
    private(set) var selection: Set<String> = []
    /// The topic under the pointer, whose fold dot shows while it is.
    var hovered: String? {
        didSet { if hovered != oldValue { canvas.needsDisplay = true } }
    }
    private(set) var zoom: CGFloat = 1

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
        floatingView.frame = scrollView.bounds
        scrollView.addSubview(floatingView)

        measurer.noteNamed = { [weak self] noteID in
            guard let self, let note = host?.mindMap(self, titleAndIconOf: noteID) else { return nil }
            return (note.title, note.icon)
        }
        viewport.contentBounds = { [weak self] in self?.layout.bounds }
        viewport.zoomChanged = { [weak self] scale in
            self?.zoom = scale
            self?.canvas.needsDisplay = true
        }
        viewport.resized = { [weak self] in
            guard let self else { return }
            // A scroll view lays out only the views it knows as its own.
            if floatingView.frame != scrollView.bounds { floatingView.frame = scrollView.bounds }
        }
        relayout()
    }

    // MARK: The document

    /// Show a stored map. False when the text is not one, and then the map
    /// that was showing stays. The steps to undo are forgotten: they were
    /// steps of what was showing before.
    @discardableResult
    func load(json: String) -> Bool {
        guard let loaded = MindMapDocument(json: json, newID: newID) else { return false }
        document = loaded
        history.clear()
        hasBegunStep = false
        selection = selection.filter(isInDocument)
        relayout()
        viewport.placeFresh()
        return true
    }

    /// Show the same map as it now is, after someone else changed it:
    /// another window, or another pane of this one. The reader stays where
    /// they are. The steps to undo are forgotten: a step kept from before
    /// would write over the other's work.
    @discardableResult
    func refresh(json: String) -> Bool {
        guard let loaded = MindMapDocument(json: json, newID: newID) else { return false }
        guard loaded != document else { return true }
        document = loaded
        history.clear()
        hasBegunStep = false
        selection = selection.filter(isInDocument)
        relayout()
        return true
    }

    /// The document to store.
    var json: String { document.json }

    /// Change the map, as one step. Recorded so that it can be undone, laid
    /// out again, and the host told. A change that changes nothing is no
    /// step.
    func change(_ work: (inout MindMapDocument) -> Void) {
        guard isEditable else { return }
        let before = document
        work(&document)
        guard document != before else { return }
        history.record(before)
        hasBegunStep = false
        afterChange()
    }

    /// The map was changed. Make everything else match, and say so.
    private func afterChange() {
        selection = selection.filter(isInDocument)
        relayout()
        host?.mindMapDidChange(self)
    }

    /// Keep the map as it is, for a change that is made in many small
    /// parts: a drag. `forgetStep` throws it away if nothing came of it.
    func beginStep() {
        guard isEditable else { return }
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
        let before = document
        work(&document)
        if document != before { afterChange() }
    }

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    func undo() {
        guard isEditable, let before = history.undo(from: document) else { return }
        hasBegunStep = false
        document = before
        afterChange()
    }

    func redo() {
        guard isEditable, let after = history.redo(from: document) else { return }
        hasBegunStep = false
        document = after
        afterChange()
    }

    // MARK: Selection

    private func isInDocument(_ id: String) -> Bool {
        document.topics[id] != nil || document.boundaries.contains { $0.id == id }
            || document.relations.contains { $0.id == id }
    }

    /// Select these, keeping only what the map holds.
    func select(_ ids: Set<String>) {
        let present = ids.filter(isInDocument)
        guard present != selection else { return }
        selection = present
        canvas.needsDisplay = true
    }

    // MARK: Layout

    /// A topic's parts, as the map was last laid out. `nil` for one that
    /// does not show.
    func box(of id: String) -> TopicBox? {
        boxes[id]
    }

    /// Lay the map out again from the document, give the canvas room for
    /// it, and draw it. Only topics that changed are measured again.
    func relayout() {
        let document = document
        var boxes: [String: TopicBox] = [:]
        var wanted: [String] = []
        layout = MapLayout.make(document) { id in
            guard let topic = document.topics[id] else { return .zero }
            let level = measurer.level(of: id, in: document, outline: false)
            let box = measurer.box(of: topic, level: level, look: document.look, isRoot: id == document.rootID)
            boxes[id] = box
            if let source = TopicMeasurer.pictureSource(of: topic), !askedForPictures.contains(source) { wanted.append(source) }
            return box.size
        }
        self.boxes = boxes
        measurer.keepOnlyBoxesUsedSinceLastTime()
        viewport.fitExtent()
        canvas.needsDisplay = true
        for source in wanted { askForPicture(source) }
    }

    // MARK: Pictures

    /// A topic's picture, once it has come.
    func picture(of topic: MapTopic) -> NSImage? {
        TopicMeasurer.pictureSource(of: topic).flatMap { pictures[$0] }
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

    /// The canvas was put in a window: its pane is on the screen.
    func canvasDidMoveToWindow() { viewport.canvasDidMoveToWindow() }

    func canvasDidFocus() {
        host?.mindMapWillBeUsed(self)
        host?.mindMapDidFocus(self)
    }

    /// The map's window became the one the keyboard goes to. The map may
    /// have had the keyboard in it all along, so nothing else says that it
    /// is about to be worked on.
    func windowBecameKey() {
        host?.mindMapWillBeUsed(self)
    }

    /// Command with the scroll wheel: closer or further, about the place
    /// under the pointer.
    func scrollZoom(by amount: CGFloat, at point: CGPoint) { viewport.scrollZoom(by: amount, at: point) }

    // MARK: Filled in by later tasks

    // The canvas passes the mouse, the keyboard, the Edit menu and drops
    // here, so that the tasks that give them meaning change only these.

    /// Task 12.
    func perform(_ command: MapCommand) {}

    /// Task 12.
    func canPerform(_ command: MapCommand) -> Bool { false }

    /// Task 12. True when the key was used.
    func keyDown(_ event: NSEvent) -> Bool { false }

    /// Task 14.
    func pointerDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags, clicks: Int) {}

    /// Task 14.
    func pointerDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {}

    /// Task 14.
    func pointerUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {}

    /// Task 17.
    func dragOperation(for pasteboard: NSPasteboard) -> NSDragOperation { [] }

    /// Task 17.
    func takeDrop(from pasteboard: NSPasteboard, at point: CGPoint) -> Bool { false }
}
