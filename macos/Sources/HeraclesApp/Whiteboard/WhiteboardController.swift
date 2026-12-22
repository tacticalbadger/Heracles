import AppKit
import Observation

/// What the pointer does on a board.
enum BoardTool: Equatable, Sendable {
    case select
    case card
    case sticky
    case shape(BoardShape)
    case arrow
    case pen
}

/// What a board asks of the app around it.
@MainActor
protocol WhiteboardHost: AnyObject {
    /// The board changed. Time to save it.
    func whiteboardDidChange(_ board: WhiteboardController)
    func whiteboardDidFocus(_ board: WhiteboardController)
    /// The board is about to be worked on: it took the keyboard, its
    /// window did, or something is being dropped on it. The time to make
    /// sure it is the newest there is.
    func whiteboardWillBeUsed(_ board: WhiteboardController)
    /// What to show for a link to a note. `nil` for a note that is gone.
    func whiteboard(_ board: WhiteboardController, titleAndIconOf noteID: String) -> (title: String, icon: String?, symbol: String)?
    func whiteboard(_ board: WhiteboardController, open noteID: String, beside: Bool)
    /// What each card's editor is given: pictures, links, pasted HTML.
    var editorHost: BlockEditorHost? { get }
}

extension WhiteboardHost {
    func whiteboardWillBeUsed(_ board: WhiteboardController) {}
}

/// A whiteboard in a pane: the board, what is selected on it, the tool in
/// hand, and the views that show them.
///
/// The document is the truth. Everything that changes the board is done to
/// the document first, as one step that can be undone, and the views are
/// then made to match. A view is kept from one change to the next, so the
/// editor of a card being typed in is never thrown away.
@MainActor
@Observable
final class WhiteboardController: NSObject {
    /// The view to put in a pane.
    var scrollView: NSScrollView { viewport.scrollView }
    @ObservationIgnored let canvas: WhiteboardCanvasView
    /// Pan, zoom and the endless canvas.
    @ObservationIgnored let viewport: CanvasViewport
    @ObservationIgnored let overlay = BoardOverlayView()
    /// Over the canvas and not magnified with it: where a card's slash
    /// menu is shown.
    @ObservationIgnored let floatingView = BoardFloatingView()
    /// The board as it was when the typing in a card began, or when what
    /// had been typed was last made a step.
    @ObservationIgnored var editingBefore: BoardDocument?
    @ObservationIgnored weak var host: WhiteboardHost?

    private(set) var document = BoardDocument()
    private(set) var selection: Set<String> = []
    /// The card whose text has the keyboard.
    private(set) var editingCard: String?
    var tool: BoardTool = .select
    var isEditable = true {
        didSet { if !isEditable { endEditingIfNeeded() } }
    }
    /// The colour of the next shape, arrow or stroke.
    var color: BoardColor = .gray
    /// The colour of the next sticky note.
    var stickyColor: BoardColor = .yellow
    private(set) var zoom: CGFloat = 1
    private(set) var layout = BoardLayout()
    private var history = BoardHistory()

    /// Lines to show while something is moved, and the box of a drag on
    /// empty canvas, and what an arrow being drawn would join.
    var guides: [BoardGuide] = [] { didSet { overlay.needsDisplay = true } }
    var box: CGRect? { didSet { overlay.needsDisplay = true } }
    var joinTarget: String? { didSet { overlay.needsDisplay = true } }

    /// What a press of the mouse has begun, until it is let go.
    @ObservationIgnored var drag = BoardDrag.none
    /// Space is held: a drag moves the canvas.
    @ObservationIgnored var isSpaceDown = false
    /// The arrow keys are being pressed one after another: one step.
    @ObservationIgnored var isNudging = false
    /// The clipboard that Copy, Cut and Paste use: the system's, unless a
    /// test says otherwise.
    @ObservationIgnored var pasteboard = NSPasteboard.general
    /// How many times the same copy has been pasted, so that each lands
    /// further on than the last, and the clipboard it was counted for.
    @ObservationIgnored var pasteCount = 0
    @ObservationIgnored var pasteChange = -1

    /// The note this board is, so that it is not linked to from itself.
    @ObservationIgnored var noteID: String?
    /// An editor that is never shown, for asking the app what editors ask
    /// it: to keep a picture, to convert pasted text.
    @ObservationIgnored lazy var askingEditor = BlockEditorController(setting: .card)

    @ObservationIgnored let newID: () -> String
    @ObservationIgnored private var views: [String: BoardItemView] = [:]
    @ObservationIgnored private var isLayingOut = false

    static let zoomRange = CanvasViewport.zoomRange
    static let zoomStep = CanvasViewport.zoomStep
    /// Room left round the board when it is fitted to the pane.
    static let fitMargin = CanvasViewport.fitMargin

    init(ids: @escaping () -> String = { UUID().uuidString.lowercased() }) {
        newID = ids
        let canvas = WhiteboardCanvasView()
        self.canvas = canvas
        viewport = CanvasViewport(canvas: canvas)
        super.init()
        canvas.controller = self
        overlay.controller = self
        canvas.addSubview(overlay)
        floatingView.frame = scrollView.bounds
        scrollView.addSubview(floatingView)

        viewport.contentBounds = { [weak self] in self.flatMap { $0.document.bounds($0.layout) } }
        viewport.extentChanged = { [weak self] extent in self?.followExtent(extent) }
        viewport.zoomChanged = { [weak self] scale in
            self?.zoom = scale
            self?.overlay.needsDisplay = true
        }
        viewport.resized = { [weak self] in
            guard let self else { return }
            // A scroll view lays out only the views it knows as its own.
            if floatingView.frame != scrollView.bounds { floatingView.frame = scrollView.bounds }
        }
        // The viewport gave the canvas its first room before it could say so.
        followExtent(viewport.extent)
    }

    // MARK: The document

    /// Show a stored board. False when the text is not one, and then the
    /// board that was showing stays. The steps to undo are forgotten: they
    /// were steps of what was showing before.
    @discardableResult
    func load(json: String) -> Bool {
        guard let loaded = BoardDocument(json: json, newID: newID) else { return false }
        endEditingIfNeeded()
        document = loaded
        history.clear()
        selection = selection.filter { loaded.item($0) != nil }
        syncViews()
        viewport.placeFresh()
        return true
    }

    /// Show the same board as it now is, after someone else changed it:
    /// another window, or another pane of this one. The reader stays where
    /// they are, and a card that is being typed in keeps its caret if it
    /// is still there. The steps to undo are forgotten: a step kept from
    /// before would write over the other's work.
    @discardableResult
    func refresh(json: String) -> Bool {
        guard let loaded = BoardDocument(json: json, newID: newID) else { return false }
        guard loaded != document else { return true }
        document = loaded
        history.clear()
        isNudging = false
        drag = .none
        selection = selection.filter { loaded.item($0) != nil }
        if let editingCard, loaded.item(editingCard) == nil { finishEditing() }
        syncViews()
        typingWasInterrupted()
        return true
    }

    /// The document to store, with whatever is being typed in a card.
    var json: String { document.json }

    /// Change the board, as one step. Recorded so that it can be undone,
    /// shown, and the host told. A change that changes nothing is no step.
    func change(_ work: (inout BoardDocument) -> Void) {
        guard isEditable else { return }
        isNudging = false
        // What has been typed in a card until now is a step of its own.
        commitTyping()
        let before = document
        work(&document)
        guard document != before else { return }
        history.record(before)
        afterChange()
    }

    /// The board was changed. Make everything else match, and say so.
    func afterChange() {
        selection = selection.filter { document.item($0) != nil }
        if let editingCard, document.item(editingCard) == nil { endEditingIfNeeded() }
        syncViews()
        if editingCard != nil { editingBefore = document }
        host?.whiteboardDidChange(self)
    }

    /// Keep a board as a step to undo, without changing anything: for what
    /// was typed in a card, which the document has already.
    func recordStep(_ before: BoardDocument) {
        history.record(before)
    }

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    func undo() {
        isNudging = false
        guard isEditable else { return }
        commitTyping()
        guard let before = history.undo(from: document) else { return }
        document = before
        afterChange()
        typingWasInterrupted()
    }

    func redo() {
        isNudging = false
        guard isEditable, let after = history.redo(from: document) else { return }
        document = after
        afterChange()
        typingWasInterrupted()
    }

    /// Put a whole board in place of this one, as part of a step begun
    /// already: what a drag does at each move of the pointer.
    func setWithinStep(_ changed: BoardDocument) {
        guard isEditable, changed != document else { return }
        document = changed
        afterChange()
    }

    /// Keep the board as it is, for a change that is made in many small
    /// parts: a drag. `forgetStep` throws it away if nothing came of it.
    func beginStep() {
        commitTyping()
        history.record(document)
    }

    func forgetStep() {
        history.forgetLast()
    }

    /// Change the board without a step of its own: part of a drag whose
    /// step was begun at the press.
    func changeWithinStep(_ work: (inout BoardDocument) -> Void) {
        guard isEditable else { return }
        let before = document
        work(&document)
        if document != before { afterChange() }
    }

    // MARK: Selection

    /// Select these things, and the whole of every group any of them is in.
    func select(_ ids: Set<String>) {
        let present = ids.filter { document.item($0).map { !$0.kind.isUnknown } ?? false }
        let whole = document.withGroups(present)
        guard whole != selection else { return }
        isNudging = false
        selection = whole
        overlay.needsDisplay = true
    }

    // MARK: Cards

    var editingCardView: WhiteboardCardView? {
        editingCard.flatMap { views[$0] as? WhiteboardCardView }
    }

    func setEditingCard(_ id: String?) {
        editingCard = id
    }

    /// Overridden in effect by the part that knows about typing in cards.
    func endEditingIfNeeded() {
        guard editingCard != nil else { return }
        finishEditing()
    }

    /// A card's text was changed in its editor. The document takes it at
    /// once, so that what is saved always has it.
    func cardTyped(_ id: String, blocks: [JSONValue]) {
        guard let index = document.items.firstIndex(where: { $0.id == id }),
            case .card(let frame, let color, let old) = document.items[index].kind, old != blocks
        else { return }
        document.items[index].kind = .card(frame: frame, color: color, blocks: blocks)
        // Typing is a change: redoing an older step now would put a board
        // from before it in place of what was just typed.
        history.forgetRedo()
        host?.whiteboardDidChange(self)
    }

    /// A card's text became taller or shorter.
    func cardHeightChanged(_ id: String) {
        guard !isLayingOut else { return }
        layoutThings()
    }

    func cardDidFocus(_ id: String) {
        host?.whiteboardWillBeUsed(self)
        host?.whiteboardDidFocus(self)
    }

    func canvasDidFocus() {
        host?.whiteboardWillBeUsed(self)
        host?.whiteboardDidFocus(self)
    }

    /// The board's window became the one the keyboard goes to. The board
    /// may have had the keyboard in it all along, so nothing else says
    /// that it is about to be worked on.
    func windowBecameKey() {
        host?.whiteboardWillBeUsed(self)
    }

    // MARK: Views

    func view(of id: String) -> NSView? { views[id] }

    /// Make the views match the document: one for each thing, kept from
    /// before where there was one, in the document's order.
    private func syncViews() {
        var ordered: [NSView] = []
        var kept: [String: BoardItemView] = [:]
        for item in document.items {
            let view = matching(views[item.id], item) ?? makeView(for: item)
            show(item, in: view)
            kept[item.id] = view
            ordered.append(view)
        }
        for (id, view) in views where kept[id] !== view { view.removeFromSuperview() }
        views = kept
        ordered.append(overlay)
        if canvas.subviews != ordered { canvas.subviews = ordered }
        layoutThings()
        overlay.needsDisplay = true
    }

    private func matching(_ view: BoardItemView?, _ item: BoardItem) -> BoardItemView? {
        guard let view else { return nil }
        switch item.kind {
        case .card: return view is WhiteboardCardView ? view : nil
        case .link: return view is BoardLinkView ? view : nil
        case .shape: return view is BoardShapeView ? view : nil
        case .arrow: return view is BoardArrowView ? view : nil
        case .ink: return view is BoardInkView ? view : nil
        case .unknown: return view is BoardUnknownView ? view : nil
        }
    }

    private func makeView(for item: BoardItem) -> BoardItemView {
        switch item.kind {
        case .card: WhiteboardCardView(itemID: item.id, controller: self)
        case .link: BoardLinkView(itemID: item.id)
        case .shape: BoardShapeView(itemID: item.id)
        case .arrow: BoardArrowView(itemID: item.id)
        case .ink: BoardInkView(itemID: item.id)
        case .unknown: BoardUnknownView(itemID: item.id)
        }
    }

    private func show(_ item: BoardItem, in view: BoardItemView) {
        switch item.kind {
        case .card(_, let color, let blocks):
            guard let card = view as? WhiteboardCardView else { return }
            card.color = color
            card.show(blocks: blocks)
            card.editor.isEditable = isEditable && editingCard == item.id
        case .link(_, _, let noteID):
            guard let link = view as? BoardLinkView else { return }
            let known = host?.whiteboard(self, titleAndIconOf: noteID)
            link.title = known?.title ?? "Missing note"
            link.icon = known?.icon
            link.symbol = known?.symbol ?? "doc.text"
            link.isMissing = known == nil
        case .shape(_, let shape, let color):
            guard let drawn = view as? BoardShapeView else { return }
            drawn.shape = shape
            drawn.color = color
        case .arrow(_, _, let heads, let color):
            guard let arrow = view as? BoardArrowView else { return }
            arrow.heads = heads
            arrow.color = color
        case .ink(let points, let width, let color):
            guard let ink = view as? BoardInkView else { return }
            ink.points = points
            ink.width = width
            ink.color = color
        case .unknown:
            view.isHidden = true
        }
    }

    /// Ask again for each picture a card shows as missing, as when files
    /// have come from the library folder. The board is not read again.
    func lookAgainForMissingPictures() {
        for case let card as WhiteboardCardView in views.values { card.editor.lookAgainForMissingPictures() }
    }

    /// Ask the app again what each link's note is called.
    func refreshLinks() {
        for item in document.items {
            if case .link = item.kind, let view = views[item.id] { show(item, in: view) }
        }
    }

    /// Put every view where the document says. Cards first: an arrow joined
    /// to a card needs to know how tall the card's text has made it.
    private func layoutThings() {
        guard !isLayingOut else { return }
        isLayingOut = true
        defer { isLayingOut = false }
        var heights: [String: CGFloat] = [:]
        for item in document.items {
            guard case .card(let frame, _, _) = item.kind, let card = views[item.id] as? WhiteboardCardView else { continue }
            if card.frame.width != frame.width { card.setFrameSize(NSSize(width: frame.width, height: card.frame.height)) }
            heights[item.id] = card.pageHeight() - BoardLayout.cardPadding * 2
        }
        layout = BoardLayout(cardHeights: heights)
        for item in document.items {
            guard let view = views[item.id] else { continue }
            if let frame = document.frame(of: item, layout) {
                if view.frame != frame { view.frame = frame }
            } else if view.frame != .zero {
                view.frame = .zero
            }
            if let arrow = view as? BoardArrowView, let ends = document.ends(of: item, layout) {
                arrow.from = ends.from
                arrow.to = ends.to
            }
        }
        viewport.fitExtent()
        overlay.needsDisplay = true
    }

    // MARK: The canvas's reach

    /// What can be seen of the board, in the board's coordinates.
    var visibleBoard: CGRect { viewport.visible }

    /// Move what is in view by this much of the board.
    func pan(by delta: CGSize) { viewport.pan(by: delta) }

    /// Scroll so that a point of the board is in the middle of the pane.
    func center(on point: CGPoint) { viewport.center(on: point) }

    /// Where the reader is: the top left of what is in view, and the zoom.
    var place: (origin: CGPoint, zoom: CGFloat) { viewport.place }

    func restore(origin: CGPoint, zoom scale: CGFloat) { viewport.restore(origin: origin, zoom: scale) }

    /// Put the board in view, if that is still to be done and can be: a
    /// board just loaded, a new one with its origin in the middle and an
    /// old one fitted to the pane and no closer than its true size, or
    /// back where the reader was. Not before the pane has a window and a
    /// size, which come after the board has its document. Once.
    func placeIfPossible() { viewport.placeIfPossible() }

    /// The canvas was put in a window: its pane is on the screen.
    func canvasDidMoveToWindow() { viewport.canvasDidMoveToWindow() }

    /// The overlay covers the whole of the canvas's room.
    private func followExtent(_ extent: CGRect) {
        overlay.frame = extent
        overlay.setBoundsOrigin(extent.origin)
    }

    // MARK: Zoom

    func zoomIn() { viewport.zoomIn() }

    func zoomOut() { viewport.zoomOut() }

    func actualSize() { viewport.actualSize() }

    /// Zoom, keeping a point of the board where it is on the screen: the
    /// middle of what is in view, when none is given.
    func zoom(to scale: CGFloat, around point: CGPoint?) { viewport.zoom(to: scale, around: point) }

    /// Show everything on the board, with a margin, and no closer than its
    /// true size.
    func zoomToFit() { viewport.zoomToFit() }
}
