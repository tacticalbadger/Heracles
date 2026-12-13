import AppKit

/// A thing that a tool is making, while the mouse is down.
enum BoardMaking {
    /// A card or a sticky note, made when the mouse comes up.
    case card(start: CGPoint, sticky: Bool)
    /// A shape, which is on the board from the moment the drag begins.
    /// `id` is `nil` until then.
    case shape(BoardShape, start: CGPoint, id: String?, before: BoardDocument)
    case arrow(start: CGPoint, from: BoardEnd, id: String?, before: BoardDocument)
    case ink(id: String, before: BoardDocument)
}

// The tools that make things: a card, a sticky note, a shape, an arrow and
// the pen. After one thing is made the tool is Select again, except the
// pen, which stays in hand.
extension WhiteboardController {
    static let cardWidth: CGFloat = 320
    static let stickySide: CGFloat = 200
    static let shapeSize = CGSize(width: 160, height: 100)
    /// An arrow shorter than this on the screen is a slip, not an arrow.
    private static let leastArrow: CGFloat = 8
    /// How far the pointer goes, on the screen, before a press is a drag.
    private static let slop: CGFloat = 3

    private func isDrag(from start: CGPoint, to point: CGPoint) -> Bool {
        hypot(point.x - start.x, point.y - start.y) * zoom >= Self.slop
    }

    private func rect(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    // MARK: Down

    func beginMaking(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        select([])
        switch tool {
        case .select:
            break
        case .card:
            drag = .making(.card(start: point, sticky: false))
        case .sticky:
            drag = .making(.card(start: point, sticky: true))
        case .shape(let shape):
            drag = .making(.shape(shape, start: point, id: nil, before: document))
        case .arrow:
            let from = joinable(at: point, in: document, not: nil).map(BoardEnd.item) ?? .point(point)
            drag = .making(.arrow(start: point, from: from, id: nil, before: document))
        case .pen:
            // A touch of the pen is a dot, so the stroke is there at once.
            let before = document
            let id = newID()
            beginStep()
            var changed = document
            changed.add(BoardItem(id: id, kind: .ink(points: [point], width: BoardDocument.strokeWidth, color: color)))
            setWithinStep(changed)
            drag = .making(.ink(id: id, before: before))
        }
    }

    // MARK: Dragged

    func continueMaking(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        guard case .making(let making) = drag else { return }
        switch making {
        case .card:
            // A card is made when the mouse comes up. Until then the box
            // shows how wide it will be.
            if case .card(let start, false) = making, isDrag(from: start, to: point) {
                box = CGRect(x: min(start.x, point.x), y: min(start.y, point.y), width: abs(point.x - start.x), height: 1)
            }
        case .shape(let shape, let start, var id, let before):
            if id == nil {
                guard isDrag(from: start, to: point) else { return }
                id = newID()
                beginStep()
                drag = .making(.shape(shape, start: start, id: id, before: before))
            }
            guard let id else { return }
            var changed = before
            changed.add(BoardItem(id: id, kind: .shape(frame: sized(rect(start, point)), shape: shape, color: color)))
            setWithinStep(changed)
        case .arrow(let start, let from, var id, let before):
            if id == nil {
                guard isDrag(from: start, to: point) else { return }
                id = newID()
                beginStep()
                drag = .making(.arrow(start: start, from: from, id: id, before: before))
            }
            guard let id else { return }
            var target = joinable(at: point, in: before, not: nil)
            // An arrow does not join a thing to itself.
            if case .item(let begun) = from, begun == target { target = nil }
            joinTarget = target
            var changed = before
            changed.add(BoardItem(id: id, kind: .arrow(from: from, to: target.map(BoardEnd.item) ?? .point(point), heads: .end, color: color)))
            setWithinStep(changed)
        case .ink(let id, _):
            guard let index = document.items.firstIndex(where: { $0.id == id }),
                case .ink(var points, let width, let color) = document.items[index].kind, points.last != point
            else { return }
            points.append(point)
            var changed = document
            changed.items[index].kind = .ink(points: points, width: width, color: color)
            setWithinStep(changed)
        }
    }

    /// A shape is never smaller than the least a thing may be.
    private func sized(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: rect.minY, width: max(rect.width, BoardDocument.leastSide), height: max(rect.height, BoardDocument.leastSide))
    }

    // MARK: Up

    func finishMaking(_ making: BoardMaking, at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        switch making {
        case .card(let start, let sticky):
            let id = newID()
            let frame: CGRect
            if sticky {
                frame = CGRect(x: start.x, y: start.y, width: Self.stickySide, height: Self.stickySide)
            } else if isDrag(from: start, to: point) {
                // As wide as the drag, and as tall as its text.
                frame = CGRect(x: min(start.x, point.x), y: min(start.y, point.y), width: max(abs(point.x - start.x), BoardDocument.leastSide), height: 0)
            } else {
                frame = CGRect(x: start.x, y: start.y, width: Self.cardWidth, height: 0)
            }
            makeCard(id: id, frame: frame, color: sticky ? stickyColor : nil)
        case .shape(let shape, let start, let id, _):
            if let id {
                finish(made: id)
            } else {
                // A click: one of the usual size, with its middle where the click was.
                let made = newID()
                let size = Self.shapeSize
                let frame = CGRect(x: start.x - size.width / 2, y: start.y - size.height / 2, width: size.width, height: size.height)
                change { $0.add(BoardItem(id: made, kind: .shape(frame: frame, shape: shape, color: self.color))) }
                finish(made: made)
            }
        case .arrow(_, _, let id, let before):
            guard let id else { return }  // A click makes no arrow, and the tool stays in hand.
            if let ends = document.ends(ofArrow: id, layout), hypot(ends.to.x - ends.from.x, ends.to.y - ends.from.y) * zoom < Self.leastArrow {
                // Too short to see: it was not meant.
                setWithinStep(before)
                forgetStep()
                return
            }
            finish(made: id)
        case .ink(let id, _):
            guard let index = document.items.firstIndex(where: { $0.id == id }),
                case .ink(let points, let width, let color) = document.items[index].kind
            else { return }
            var changed = document
            changed.items[index].kind = .ink(points: BoardInk.thinned(points), width: width, color: color)
            setWithinStep(changed)
        // The pen stays in hand, and nothing is selected: the next stroke
        // begins wherever it is put down.
        }
    }

    /// One thing was made: it is selected, and the tool is put down.
    private func finish(made id: String) {
        tool = .select
        select([id])
    }

    private func makeCard(id: String, frame: CGRect, color: BoardColor?) {
        change { $0.add(BoardItem(id: id, kind: .card(frame: frame, color: color, blocks: []))) }
        finish(made: id)
        // A card is made to be typed in.
        beginEditing(id)
    }

    /// A double-click on empty canvas, with no tool in hand, makes a card.
    func doubleClickOnCanvas(at point: CGPoint) {
        makeCard(id: newID(), frame: CGRect(x: point.x, y: point.y, width: Self.cardWidth, height: 0), color: nil)
    }
}
