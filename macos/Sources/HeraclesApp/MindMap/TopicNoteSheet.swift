import AppKit

/// A topic's note, open in a sheet under its topic: the editor every page
/// has, set up as a whiteboard's card is.
///
/// The sheet lies in the map's floating layer, so it is the same size at
/// every zoom. A card's editor has no scroll view of its own, because its
/// page is as tall as its text; the sheet gives it one, so that a long note
/// scrolls inside a sheet that stops growing. The controller decides where
/// the sheet goes and when it opens and closes; the sheet shows the note,
/// and is its editor's host, handing what is typed to the controller and
/// what editors ask of the app to the map's host.
@MainActor
final class TopicNoteSheet: NSView, BlockEditorHost {
    let editor = BlockEditorController(setting: .card)
    let topicID: String
    weak var controller: MindMapController?
    /// Holds the editor's page, which scrolls once the note is taller than the sheet.
    let scrollView = NSScrollView()
    /// The blocks the editor was last given, or last said it holds.
    private(set) var shown: [JSONValue]?
    /// How tall the editor's page is at the sheet's width.
    private(set) var textHeight: CGFloat = 0

    static let width: CGFloat = 360
    static let tallest: CGFloat = 420
    /// The least a sheet cut to the room in the pane is: a line or two.
    static let shortest: CGFloat = 60
    /// Between the sheet's edge and its text's scroll view: room for the
    /// hairline and the rounded corner, which the scroll view would cover.
    static let inset: CGFloat = 4
    static let corner: CGFloat = 8

    init(topicID: String, controller: MindMapController) {
        self.topicID = topicID
        self.controller = controller
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 2 * Self.inset))
        editor.host = self
        // The editor's slash menu is drawn above the sheet, not clipped by it.
        editor.floatingHost = { [weak controller] in controller?.floatingView }
        // Its panels go where the map's go, which a test can catch, and its
        // clipboard and remembered emoji are the map's.
        editor.showPanel = { [weak controller] panel, anchor, view in controller?.showPanel(panel, anchor, view) }
        editor.pasteboard = controller.pasteboard
        editor.emojiMemory = controller.emojiMemory
        editor.onHeight = { [weak self] height in
            guard let self, abs(height - textHeight) > 0.5 else { return }
            textHeight = height
            self.controller?.noteSheetHeightChanged()
            revealCaret()
        }

        scrollView.frame = bounds.insetBy(dx: Self.inset, dy: Self.inset)
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.documentView = editor.page
        addSubview(scrollView)

        // A soft shadow, as a whiteboard's card has.
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.shadowBlurRadius = 5
        wantsLayer = true
        self.shadow = shadow
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    /// Show these blocks. The editor is loaded only when they are not what
    /// it holds already, so that typing is never interrupted by its own echo.
    func show(blocks: [JSONValue]) {
        guard blocks != shown else { return }
        shown = blocks
        editor.load(json: BoardDocument.cardDocument(blocks))
        textHeight = pageHeight()
    }

    /// How tall the sheet wants to be: its text and its insets, no taller
    /// than the tallest a sheet is.
    var fittingHeight: CGFloat {
        min(ceil(textHeight) + 2 * Self.inset, Self.tallest)
    }

    /// Keep the line with the caret in sight in the sheet's own scroll
    /// view, as the note grows past what the sheet shows. The text view's
    /// own way to its caret scrolls only a scroll view whose document it
    /// is, and here the page is the document: so the line is scrolled to.
    func revealCaret() {
        guard let text = window?.firstResponder as? BlockTextView, text.isDescendant(of: editor.page) else { return }
        let caret = text.selectedRange().upperBound
        let lines = text.lines
        let line = lines.last { $0.range.location <= caret } ?? lines.first
        text.scrollToVisible((line?.frame ?? text.bounds).insetBy(dx: 0, dy: -4))
    }

    /// How tall the editor's page is at the width there is for it.
    private func pageHeight() -> CGFloat {
        let width = scrollView.contentSize.width
        if abs(editor.page.frame.width - width) > 0.5 {
            editor.page.setFrameSize(NSSize(width: width, height: editor.page.frame.height))
        }
        editor.page.layoutBlocks()
        return editor.page.frame.height
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let inner = bounds.insetBy(dx: Self.inset, dy: Self.inset)
        if scrollView.frame != inner { scrollView.frame = inner }
        // The page is as wide as the room inside the scroll view, which a
        // scroller that takes room makes narrower.
        if abs(editor.page.frame.width - scrollView.contentSize.width) > 0.5 { textHeight = pageHeight() }
    }

    /// A click on the sheet's edge, outside its text, is the sheet's: it
    /// must not reach the map under it.
    override func mouseDown(with event: NSEvent) {}

    override func draw(_ dirtyRect: NSRect) {
        let body = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: Self.corner, yRadius: Self.corner)
        NSColor.textBackgroundColor.setFill()
        body.fill()
        NSColor.separatorColor.setStroke()
        body.lineWidth = 1
        body.stroke()
    }

    // MARK: What the editor asks

    func editorDidChange(_ editor: BlockEditorController) {
        let blocks = BoardDocument.blocks(ofCardDocument: editor.json)
        shown = blocks
        controller?.noteTyped(topicID, blocks: blocks)
        revealCaret()
    }

    func editorDidFocus(_ editor: BlockEditorController) {
        controller?.noteDidFocus()
    }

    private var outer: BlockEditorHost? { controller?.host?.editorHost }

    func editor(_ editor: BlockEditorController, openLink href: String) {
        outer?.editor(editor, openLink: href)
    }

    func editor(_ editor: BlockEditorController, storeImage data: Data, mime: String) -> String? {
        outer?.editor(editor, storeImage: data, mime: mime)
    }

    func editor(_ editor: BlockEditorController, loadImage source: String, completion: @escaping @MainActor (NSImage?) -> Void) {
        guard let outer else {
            completion(nil)
            return
        }
        outer.editor(editor, loadImage: source, completion: completion)
    }

    func editor(_ editor: BlockEditorController, documentFromHTML html: String) -> String? {
        outer?.editor(editor, documentFromHTML: html)
    }

    func editor(_ editor: BlockEditorController, copyLinkToBlock id: String) {
        outer?.editor(editor, copyLinkToBlock: id)
    }

    func editor(_ editor: BlockEditorController, tableContextChanged context: TableContext?) {
        outer?.editor(editor, tableContextChanged: context)
    }
}
