import AppKit

/// A card on a board: a sheet that holds the page of a real note editor.
/// A sticky note is a card with a colour.
///
/// The editor is the one every page has, set up for a card: its page is
/// put straight into this view and is as tall as its text. The card is
/// typed in only while it is the one being typed in. The rest of the time
/// its editor shows the text and takes nothing.
final class WhiteboardCardView: BoardItemView, BlockEditorHost {
    let editor = BlockEditorController(setting: .card)
    weak var controller: WhiteboardController?
    var color: BoardColor? { didSet { if color != oldValue { needsDisplay = true } } }
    /// The blocks the editor was last given, or last said it holds.
    private var shown: [JSONValue]?

    static let corner: CGFloat = 8

    init(itemID: String, controller: WhiteboardController) {
        self.controller = controller
        super.init(itemID: itemID)
        editor.host = self
        editor.isEditable = false
        editor.page.setFrameOrigin(.zero)
        // A card that is not being typed in leaves a drop to the canvas:
        // its page would refuse a picture, and the drag would go nowhere.
        editor.page.unregisterDraggedTypes()
        addSubview(editor.page)
        editor.onHeight = { [weak self] _ in
            guard let self else { return }
            self.controller?.cardHeightChanged(self.itemID)
        }
        // A soft shadow. It is the view's and not drawn, so a PDF of the
        // board has the card's edge without it.
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.shadowBlurRadius = 5
        wantsLayer = true
        self.shadow = shadow
    }

    /// Show these blocks. The editor is loaded only when they are not what
    /// it holds already, so that typing is never interrupted by its own echo.
    func show(blocks: [JSONValue]) {
        guard blocks != shown else { return }
        shown = blocks
        editor.load(json: BoardDocument.cardDocument(blocks))
    }

    /// How tall the editor's page is at the card's width.
    func pageHeight() -> CGFloat {
        if abs(editor.page.frame.width - bounds.width) > 0.5 {
            editor.page.setFrameSize(NSSize(width: bounds.width, height: editor.page.frame.height))
        }
        editor.page.layoutBlocks()
        return editor.page.frame.height
    }

    override func draw(_ dirtyRect: NSRect) {
        let body = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: Self.corner, yRadius: Self.corner)
        NSColor.textBackgroundColor.setFill()
        body.fill()
        if let color {
            color.nsColor.withAlphaComponent(0.28).setFill()
            body.fill()
        }
        (color?.nsColor.withAlphaComponent(0.55) ?? NSColor.separatorColor).setStroke()
        body.lineWidth = 1
        body.stroke()
    }

    // MARK: What the editor asks

    func editorDidChange(_ editor: BlockEditorController) {
        let blocks = BoardDocument.blocks(ofCardDocument: editor.json)
        shown = blocks
        controller?.cardTyped(itemID, blocks: blocks)
    }

    func editorDidFocus(_ editor: BlockEditorController) {
        controller?.cardDidFocus(itemID)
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
