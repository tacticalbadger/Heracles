import Foundation

/// The steps of a board that can be undone: the board as it was before
/// each. A board is a value, and one that shares most of itself with the
/// one before costs little to keep.
struct BoardHistory: Sendable {
    static let limit = 100

    private var past: [BoardDocument] = []
    private var future: [BoardDocument] = []

    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    /// Keep the board as it is, before something is done to it. What had
    /// been undone can no longer be redone.
    mutating func record(_ before: BoardDocument) {
        past.append(before)
        if past.count > Self.limit { past.removeFirst(past.count - Self.limit) }
        future.removeAll()
    }

    /// Throw away the last step kept: nothing came of it.
    mutating func forgetLast() {
        _ = past.popLast()
    }

    /// The board as it was before the last step. `nil` with none to undo.
    mutating func undo(from current: BoardDocument) -> BoardDocument? {
        guard let before = past.popLast() else { return nil }
        future.append(current)
        return before
    }

    mutating func redo(from current: BoardDocument) -> BoardDocument? {
        guard let after = future.popLast() else { return nil }
        past.append(current)
        return after
    }

    /// Something was done that is no step of its own. What had been
    /// undone can no longer be redone.
    mutating func forgetRedo() {
        future.removeAll()
    }

    mutating func clear() {
        past.removeAll()
        future.removeAll()
    }
}
