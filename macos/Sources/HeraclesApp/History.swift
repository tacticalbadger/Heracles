import Foundation

/// The steps of a document that can be undone: the document as it was
/// before each. A whiteboard and a mind map each keep theirs this way. A
/// document is a value, and one that shares most of itself with the one
/// before costs little to keep.
struct History<Value: Equatable & Sendable>: Sendable {
    // A generic type cannot store a static value, so this is worked out.
    static var limit: Int { 100 }

    private var past: [Value] = []
    private var future: [Value] = []

    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    /// Keep the document as it is, before something is done to it. What had
    /// been undone can no longer be redone.
    mutating func record(_ before: Value) {
        past.append(before)
        if past.count > Self.limit { past.removeFirst(past.count - Self.limit) }
        future.removeAll()
    }

    /// Throw away the last step kept: nothing came of it.
    mutating func forgetLast() {
        _ = past.popLast()
    }

    /// The document as it was before the last step. `nil` with none to undo.
    mutating func undo(from current: Value) -> Value? {
        guard let before = past.popLast() else { return nil }
        future.append(current)
        return before
    }

    mutating func redo(from current: Value) -> Value? {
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
