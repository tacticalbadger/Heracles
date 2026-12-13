import AppKit

/// A thing that a tool is making, while the mouse is down.
enum BoardMaking {
    case nothing
}

// The tools that make things. (Filled in with the part on tools.)
extension WhiteboardController {
    func beginMaking(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {}

    func continueMaking(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {}

    func finishMaking(_ making: BoardMaking, at point: CGPoint, modifiers: NSEvent.ModifierFlags) {}

    func doubleClickOnCanvas(at point: CGPoint) {}
}
