import AppKit

/// Measures and draws the text of a table's cells.
///
/// A table draws its cells itself and has a text view only for the one
/// being typed in. The text is laid out here by the same engine the text
/// view uses (TextKit 2), with the same room and the same settings, so that
/// a cell's text wraps the same and sits in the same place whether it is
/// drawn or being typed, and does not shift when it is clicked into.
///
/// One layout is kept and given each text in turn. `layouts` counts how
/// many texts have been laid out, which is how a test knows that typing in
/// one cell does not lay out the whole table again.
@MainActor
final class CellTextLayout {
    private let content = NSTextContentStorage()
    private let layout = NSTextLayoutManager()
    private let container = NSTextContainer(size: NSSize(width: 100, height: 0))
    private(set) var layouts = 0

    init() {
        // As a block's text view has it.
        container.lineFragmentPadding = 0
        layout.textContainer = container
        content.addTextLayoutManager(layout)
    }

    private func lay(_ text: NSAttributedString, width: CGFloat) {
        container.size = NSSize(width: max(width, 1), height: 0)
        content.attributedString = text
        layout.ensureLayout(for: layout.documentRange)
        layouts += 1
    }

    /// The height a text needs at a width: at least one line of the
    /// editor's body text, which is what an empty cell is.
    func height(of text: NSAttributedString, width: CGFloat) -> CGFloat {
        lay(text, width: width)
        let font = text.length > 0 ? text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont : nil
        let line = EditorTheme.lineHeight(of: font ?? .systemFont(ofSize: EditorTheme.bodySize))
        return ceil(max(layout.usageBoundsForTextContainer.height, line))
    }

    /// The width a text needs to stand on as few lines as it has line
    /// breaks: its longest line, unwrapped.
    func naturalWidth(of text: NSAttributedString) -> CGFloat {
        text.length == 0 ? 0 : ceil(text.size().width)
    }

    /// Draw a text from the top left of a rectangle, wrapped to its width,
    /// into the current graphics context, which must be flipped.
    func draw(_ text: NSAttributedString, in rect: NSRect) {
        guard text.length > 0, let context = NSGraphicsContext.current?.cgContext else { return }
        lay(text, width: rect.width)
        layout.enumerateTextLayoutFragments(from: layout.documentRange.location, options: [.ensuresLayout]) { fragment in
            let frame = fragment.layoutFragmentFrame
            fragment.draw(at: CGPoint(x: rect.minX + frame.minX, y: rect.minY + frame.minY), in: context)
            return true
        }
    }
}
