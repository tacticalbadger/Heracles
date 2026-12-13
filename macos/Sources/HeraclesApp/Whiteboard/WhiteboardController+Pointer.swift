import AppKit

enum BoardSide: Equatable, Sendable {
    case top, bottom, left, right
}

/// Something of a selected thing that a drag takes hold of.
enum BoardHandle: Equatable, Sendable {
    case corner(top: Bool, left: Bool)
    case side(BoardSide)
    case arrowEnd(from: Bool)
}

/// What a press of the mouse has begun.
enum BoardDrag {
    case none
    /// Pressed on a thing. A move, once the pointer has gone far enough.
    case pending(start: CGPoint)
    /// `before` is the board at the press, and `original` the board the
    /// move is worked out from: the same, unless a copy was made first.
    case move(start: CGPoint, before: BoardDocument, original: BoardDocument, ids: Set<String>)
    case box(start: CGPoint, base: Set<String>)
    case resize(id: String, handle: BoardHandle, original: BoardDocument, frame: CGRect)
    case arrowEnd(id: String, from: Bool, original: BoardDocument)
    case pan(last: CGPoint)
    /// A thing being made by a tool: see the part on tools.
    case making(BoardMaking)
}

// What the mouse does on a board. The canvas calls these from mouseDown,
// mouseDragged and mouseUp, with the pointer's place on the board. There
// is no loop here waiting for events, so a test can make the same calls.
extension WhiteboardController {
    /// How near counts as on: six points as the screen shows them.
    var reach: CGFloat { 6 / max(zoom, 0.01) }
    /// How far the pointer goes, on the screen, before a press is a drag.
    private static let slop: CGFloat = 3

    // MARK: Handles

    /// Where the handles of what is selected are: the eight of one card or
    /// shape selected alone, or the two sides of a link.
    func handlePoints() -> [CGPoint] {
        handles().map(\.point)
    }

    private func handles() -> [(handle: BoardHandle, point: CGPoint)] {
        guard isEditable, selection.count == 1, let id = selection.first, let item = document.item(id),
            let frame = document.frame(of: item, layout)
        else { return [] }
        let sides: [(BoardHandle, CGPoint)] = [
            (.side(.left), CGPoint(x: frame.minX, y: frame.midY)), (.side(.right), CGPoint(x: frame.maxX, y: frame.midY)),
        ]
        switch item.kind {
        case .card, .shape:
            return [
                (.corner(top: true, left: true), CGPoint(x: frame.minX, y: frame.minY)),
                (.corner(top: true, left: false), CGPoint(x: frame.maxX, y: frame.minY)),
                (.corner(top: false, left: true), CGPoint(x: frame.minX, y: frame.maxY)),
                (.corner(top: false, left: false), CGPoint(x: frame.maxX, y: frame.maxY)),
                (.side(.top), CGPoint(x: frame.midX, y: frame.minY)), (.side(.bottom), CGPoint(x: frame.midX, y: frame.maxY)),
            ] + sides
        case .link:
            return sides
        case .arrow, .ink, .unknown:
            return []
        }
    }

    /// The handle at a point, if one of what is selected is there.
    func handle(at point: CGPoint) -> BoardHandle? {
        guard isEditable, selection.count == 1, let id = selection.first, let item = document.item(id) else { return nil }
        let near = reach * 1.2
        if item.kind.isArrow, let ends = document.ends(of: item, layout) {
            if hypot(point.x - ends.to.x, point.y - ends.to.y) <= near { return .arrowEnd(from: false) }
            if hypot(point.x - ends.from.x, point.y - ends.from.y) <= near { return .arrowEnd(from: true) }
            return nil
        }
        return handles().first { hypot(point.x - $0.point.x, point.y - $0.point.y) <= near }?.handle
    }

    // MARK: Down

    func pointerDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags, clicks: Int) {
        isNudging = false
        drag = .none
        // A click in the card being typed in, where it has no text, goes
        // on typing: a sticky note is mostly empty, and a click there is
        // how a person goes back to it.
        if let typing = editingCard, tool == .select, !isSpaceDown, handle(at: point) == nil,
            document.item(at: point, layout, reach: reach) == typing, let card = view(of: typing) as? WhiteboardCardView
        {
            placeCaret(in: card.editor, at: point)
            return
        }
        endEditingIfNeeded()
        if isSpaceDown {
            drag = .pan(last: point)
            return
        }
        if tool != .select, isEditable {
            beginMaking(at: point, modifiers: modifiers)
            return
        }
        if let handle = handle(at: point), let id = selection.first, let frame = document.frame(of: id, layout) {
            beginStep()
            if case .arrowEnd(let from) = handle {
                drag = .arrowEnd(id: id, from: from, original: document)
            } else {
                drag = .resize(id: id, handle: handle, original: document, frame: frame)
            }
            return
        }
        if let id = document.item(at: point, layout, reach: reach) {
            if clicks >= 2 {
                doubleClick(on: id, at: point, modifiers: modifiers)
                return
            }
            let group = document.withGroups([id])
            if modifiers.contains(.shift) {
                select(selection.isSuperset(of: group) ? selection.subtracting(group) : selection.union(group))
                return
            }
            if !selection.contains(id) { select(group) }
            if isEditable { drag = .pending(start: point) }
            return
        }
        if clicks >= 2, isEditable {
            doubleClickOnCanvas(at: point)
            return
        }
        if !modifiers.contains(.shift) { select([]) }
        drag = .box(start: point, base: modifiers.contains(.shift) ? selection : [])
    }

    private func doubleClick(on id: String, at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        guard let item = document.item(id) else { return }
        switch item.kind {
        case .link(_, _, let noteID):
            host?.whiteboard(self, open: noteID, beside: modifiers.contains(.command))
        case .card:
            select([id])
            beginEditing(id, at: point)
        case .shape, .arrow, .ink, .unknown:
            select(document.withGroups([id]))
        }
    }

    // MARK: Dragged

    func pointerDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        switch drag {
        case .none:
            break
        case .pending(let start):
            guard hypot(point.x - start.x, point.y - start.y) * zoom >= Self.slop else { return }
            let before = document
            beginStep()
            var ids = selection
            if modifiers.contains(.option) {
                // A copy is made, and the copy is what moves.
                var copied = document
                ids = copied.paste(document.copied(selection, layout), by: .zero, newID: newID)
                setWithinStep(copied)
                select(ids)
            }
            drag = .move(start: start, before: before, original: document, ids: ids)
            move(to: point, modifiers: modifiers)
        case .move:
            move(to: point, modifiers: modifiers)
        case .box(let start, let base):
            let dragged = CGRect(x: min(start.x, point.x), y: min(start.y, point.y), width: abs(point.x - start.x), height: abs(point.y - start.y))
            box = dragged
            select(base.union(document.items(touching: dragged, layout)))
        case .resize(let id, let handle, let original, let frame):
            resize(id, by: handle, from: frame, in: original, to: point, modifiers: modifiers)
        case .arrowEnd(let id, let from, let original):
            let target = joinable(at: point, in: original, not: id)
            joinTarget = target
            var changed = original
            changed.setEnd(target.map(BoardEnd.item) ?? .point(point), ofArrow: id, from: from)
            setWithinStep(changed)
        case .pan(let last):
            // The canvas moves under the pointer, so the same place on the
            // screen is the same place on the board again afterwards.
            pan(by: CGSize(width: last.x - point.x, height: last.y - point.y))
        case .making:
            continueMaking(to: point, modifiers: modifiers)
        }
    }

    /// The frames of what things are lined up with: what has an inside, is
    /// not among those being moved, and is in view or near it.
    private func snapTargets(in board: BoardDocument, not ids: Set<String>) -> [CGRect] {
        let near = visibleBoard.insetBy(dx: -200, dy: -200)
        return board.items.filter { !ids.contains($0.id) && $0.kind.isSolid }.compactMap { board.frame(of: $0, layout) }
            .filter { near.isEmpty || $0.intersects(near) }
    }

    private func move(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        guard case .move(let start, _, let original, let ids) = drag else { return }
        var offset = CGSize(width: point.x - start.x, height: point.y - start.y)
        var lines: [BoardGuide] = []
        // Command held turns snapping off.
        if !modifiers.contains(.command) {
            var moving: CGRect?
            for id in ids {
                guard let item = original.item(id), item.kind.isSolid, let frame = original.frame(of: item, layout) else { continue }
                moving = moving?.union(frame) ?? frame
            }
            if let moving {
                let snapped = BoardSnap.move(
                    moving.offsetBy(dx: offset.width, dy: offset.height), among: snapTargets(in: original, not: ids), reach: reach)
                offset.width += snapped.offset.width
                offset.height += snapped.offset.height
                lines = snapped.guides
            }
        }
        guides = lines
        var changed = original
        changed.move(ids, by: offset)
        setWithinStep(changed)
    }

    private func resize(
        _ id: String, by handle: BoardHandle, from frame: CGRect, in original: BoardDocument, to point: CGPoint,
        modifiers: NSEvent.ModifierFlags
    ) {
        let least = BoardDocument.leastSide
        var movesLeft = false, movesRight = false, movesTop = false, movesBottom = false
        switch handle {
        case .corner(let top, let left):
            movesTop = top
            movesBottom = !top
            movesLeft = left
            movesRight = !left
        case .side(.left): movesLeft = true
        case .side(.right): movesRight = true
        case .side(.top): movesTop = true
        case .side(.bottom): movesBottom = true
        case .arrowEnd: return
        }
        var x = point.x
        var y = point.y
        var lines: [BoardGuide] = []
        if !modifiers.contains(.command) {
            let targets = snapTargets(in: original, not: [id])
            if movesLeft || movesRight {
                let snapped = BoardSnap.edge(x, vertical: true, among: targets, reach: reach)
                x = snapped.value
                if let guide = snapped.guide { lines.append(guide) }
            }
            if movesTop || movesBottom {
                let snapped = BoardSnap.edge(y, vertical: false, among: targets, reach: reach)
                y = snapped.value
                if let guide = snapped.guide { lines.append(guide) }
            }
        }
        guides = lines

        var left = frame.minX, right = frame.maxX, top = frame.minY, bottom = frame.maxY
        // The edge that moves never passes the one that stays.
        if movesLeft { left = min(x, right - least) }
        if movesRight { right = max(x, left + least) }
        if movesTop { top = min(y, bottom - least) }
        if movesBottom { bottom = max(y, top + least) }
        // With Shift a shape keeps its proportions, from the corner that stays.
        if modifiers.contains(.shift), case .corner = handle, case .shape = original.item(id)?.kind, frame.width > 0 {
            let height = (right - left) * frame.height / frame.width
            if movesTop { top = bottom - height } else { bottom = top + height }
        }
        var height = bottom - top
        // A card's side sets its width and nothing else. The least it may
        // be tall is as it was kept, not as tall as its text made it.
        if !movesTop, !movesBottom, case .card(let kept, _, _) = original.item(id)?.kind { height = kept.height }
        var changed = original
        changed.resize(id, to: CGRect(x: left, y: top, width: right - left, height: height))
        setWithinStep(changed)
    }

    /// The thing an arrow's end at this point would be on.
    func joinable(at point: CGPoint, in board: BoardDocument, not arrow: String?) -> String? {
        board.items.reversed().first { item in
            item.id != arrow && item.kind.isSolid && (board.frame(of: item, layout)?.contains(point) ?? false)
        }?.id
    }

    // MARK: Up

    func pointerUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        let ended = drag
        drag = .none
        guides = []
        box = nil
        joinTarget = nil
        switch ended {
        case .move(_, let before, _, _):
            if document == before { forgetStep() }
        case .resize(_, _, let original, _), .arrowEnd(_, _, let original):
            if document == original { forgetStep() }
        case .making(let making):
            finishMaking(making, at: point, modifiers: modifiers)
        case .none, .pending, .box, .pan:
            break
        }
    }

    // MARK: The scroll wheel

    /// Command with the scroll wheel: closer or further, about the place
    /// under the pointer.
    func scrollZoom(by amount: CGFloat, at point: CGPoint) {
        zoom(to: zoom * (1 + amount), around: point)
    }
}
