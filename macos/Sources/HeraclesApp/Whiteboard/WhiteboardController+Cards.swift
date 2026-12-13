import AppKit

// Typing in a card. (Beginning and ending it comes with the pointer and
// the keys.)
extension WhiteboardController {
    /// The typing in a card is over.
    func finishEditing() {
        guard let id = editingCard else { return }
        setEditingCard(nil)
        if let card = view(of: id) as? WhiteboardCardView {
            card.editor.isEditable = false
            if let window = canvas.window, let responder = window.firstResponder as? NSView, responder.isDescendant(of: card) {
                window.makeFirstResponder(canvas)
            }
        }
    }

    /// Where the handles of what is selected are, for the view that draws
    /// them. Filled in with the pointer.
    func handlePoints() -> [CGPoint] { [] }
}
