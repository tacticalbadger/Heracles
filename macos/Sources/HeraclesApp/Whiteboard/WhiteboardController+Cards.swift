import AppKit

/// Lies over a whiteboard's canvas, inside its scroll view, and is not
/// magnified with it. What floats over a card's text is put here: the
/// slash menu. It takes a click only where one of those is.
final class BoardFloatingView: NSView {
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}

// Typing in a card.
//
// A card is typed in with the editor every page has. While it is, its text
// takes the mouse and the keyboard, and everything typed goes into the
// document at once, so what is saved always has it. Typing is undone
// inside the card while the caret is there. When the caret leaves, all
// that was typed is one step of the board's.
extension WhiteboardController {
    /// Put the keyboard in a card's text: at the end of the block under a
    /// point of the board, or at the end of the card.
    func beginEditing(_ cardID: String, at point: CGPoint? = nil) {
        guard isEditable, editingCard != cardID, let card = view(of: cardID) as? WhiteboardCardView else { return }
        endEditingIfNeeded()
        select([cardID])
        setEditingCard(cardID)
        editingBefore = document
        let editor = card.editor
        editor.isEditable = true
        // Escape ends the typing, once the slash menu has had it.
        editor.onEscape = { [weak self] in
            self?.endEditingIfNeeded()
            return true
        }
        // With nothing of its own left to undo, the card hands on to the board.
        editor.outerUndo = OuterUndo(
            canUndo: { [weak self] in self?.canUndo ?? false }, undo: { [weak self] in self?.undo() },
            canRedo: { [weak self] in self?.canRedo ?? false }, redo: { [weak self] in self?.redo() })
        editor.floatingHost = { [weak self] in self?.floatingView }
        // A picture dropped on the card being typed in goes into it.
        editor.page.registerForDraggedTypes([.fileURL])

        placeCaret(in: editor, at: point)
    }

    /// Put the caret at the end of the block nearest a point of the board,
    /// or with no point at the end of the card.
    func placeCaret(in editor: BlockEditorController, at point: CGPoint?) {
        let page = editor.page!
        if let point, let block = page.blockView(at: page.convert(point, from: canvas), nearest: true)?.block, block.hasText {
            editor.select(.caret(block.id, block.text.length))
        } else {
            caretAtEnd(of: editor)
        }
    }

    /// Put the caret after the last of a card's text. Not the editor's own
    /// way to its end, which in a page begins a new line to write on: a
    /// card would grow a line each time it was gone into.
    private func caretAtEnd(of editor: BlockEditorController) {
        if let last = editor.document.stops.last(where: \.hasText) {
            editor.select(.caret(last.id, last.text.length))
        } else {
            editor.focusEnd()
        }
    }

    /// The typing in a card is over. The card stays selected, and the
    /// keyboard is the board's again.
    func finishEditing() {
        guard let id = editingCard else { return }
        commitTyping()
        setEditingCard(nil)
        editingBefore = nil
        guard let card = view(of: id) as? WhiteboardCardView else { return }
        let editor = card.editor
        editor.closeSlashMenu()
        editor.select(.none)
        editor.isEditable = false
        editor.onEscape = nil
        editor.outerUndo = nil
        editor.page.unregisterDraggedTypes()
        if let window = canvas.window, let responder = window.firstResponder as? NSView, responder.isDescendant(of: card) {
            window.makeFirstResponder(canvas)
        }
    }

    /// Make one step of what has been typed in the card since the typing
    /// began, or since the last time this was done. Before anything else
    /// is done to the board, so that undoing that leaves the typing.
    func commitTyping() {
        guard let id = editingCard, let before = editingBefore else { return }
        editingBefore = document
        // Only the card's own text counts. If the card is gone from either,
        // there is nothing typed to keep a step for.
        guard let was = before.item(id), let now = document.item(id), was.kind != now.kind else { return }
        recordStep(before)
    }

    /// The board was put back to another state while a card is being typed
    /// in. The typing starts again from there, with its caret.
    func typingWasInterrupted() {
        guard let id = editingCard else { return }
        guard document.item(id) != nil, let card = view(of: id) as? WhiteboardCardView else {
            finishEditing()
            return
        }
        editingBefore = document
        card.editor.isEditable = true
        if case .none = card.editor.selection { caretAtEnd(of: card.editor) }
    }
}
