import CoreGraphics
import Foundation

/// What only the views know of a board: how tall each card's text is.
struct BoardLayout: Equatable, Sendable {
    /// The height of each card's text, by the card's id. A card is that
    /// tall and its padding, or as tall as it was pulled if that is more.
    var cardHeights: [String: CGFloat] = [:]

    /// Room between a card's edge and its text, all round.
    static let cardPadding: CGFloat = 12
    /// The text of a card nobody has measured yet: a line.
    static let unmeasured: CGFloat = 20
    static let linkHeight: CGFloat = 40
    /// Room round an arrow's line for its head.
    static let arrowMargin: CGFloat = 8
}

// Where things are. All of it is arithmetic on the document and the
// cards' heights: no view is asked anything.
extension BoardDocument {
    /// Where a thing is on the board. `nil` for what is not there, and for
    /// what this version does not know.
    func frame(of id: String, _ layout: BoardLayout) -> CGRect? {
        item(id).flatMap { frame(of: $0, layout) }
    }

    func frame(of item: BoardItem, _ layout: BoardLayout) -> CGRect? {
        switch item.kind {
        case .card(let frame, _, _):
            let text = layout.cardHeights[item.id] ?? BoardLayout.unmeasured
            return CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: max(frame.height, text + BoardLayout.cardPadding * 2))
        case .link(let origin, let width, _):
            return CGRect(x: origin.x, y: origin.y, width: width, height: BoardLayout.linkHeight)
        case .shape(let frame, _, _):
            return frame
        case .arrow:
            guard let ends = ends(of: item, layout) else { return nil }
            return Self.bounding([ends.from, ends.to]).insetBy(dx: -BoardLayout.arrowMargin, dy: -BoardLayout.arrowMargin)
        case .ink(let points, let width, _):
            guard !points.isEmpty else { return nil }
            return Self.bounding(points).insetBy(dx: -width / 2, dy: -width / 2)
        case .unknown:
            return nil
        }
    }

    private static func bounding(_ points: [CGPoint]) -> CGRect {
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max() else { return .zero }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// The two ends of an arrow as it is drawn. An end on a thing is where
    /// the line meets that thing's edge, on the way to its middle.
    func ends(ofArrow id: String, _ layout: BoardLayout) -> (from: CGPoint, to: CGPoint)? {
        item(id).flatMap { ends(of: $0, layout) }
    }

    func ends(of item: BoardItem, _ layout: BoardLayout) -> (from: CGPoint, to: CGPoint)? {
        guard case .arrow(let from, let to, _, _) = item.kind else { return nil }
        let fromAim = aim(from, layout)
        let toAim = aim(to, layout)
        return (meeting(from, toward: toAim, layout), meeting(to, toward: fromAim, layout))
    }

    /// What an end is on: its frame and outline. `nil` for a point, and for
    /// an end that names nothing that has a place.
    private func target(_ end: BoardEnd, _ layout: BoardLayout) -> (frame: CGRect, shape: BoardShape)? {
        guard case .item(let id) = end, let item = item(id) else { return nil }
        // An arrow joins things that have an inside, not other lines.
        if case .arrow = item.kind { return nil }
        guard let frame = frame(of: item, layout) else { return nil }
        if case .shape(_, let shape, _) = item.kind { return (frame, shape) }
        return (frame, .rectangle)
    }

    /// The point an arrow's other end is drawn toward.
    private func aim(_ end: BoardEnd, _ layout: BoardLayout) -> CGPoint {
        switch end {
        case .point(let point): point
        // An end that names nothing is where the arrow would have begun.
        case .item: target(end, layout).map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? .zero
        }
    }

    private func meeting(_ end: BoardEnd, toward other: CGPoint, _ layout: BoardLayout) -> CGPoint {
        guard let target = target(end, layout) else { return aim(end, layout) }
        return BoardGeometry.edge(of: target.frame, shape: target.shape, toward: other)
    }

    /// What bounds everything on the board. `nil` for a board with nothing
    /// that has a place.
    func bounds(_ layout: BoardLayout) -> CGRect? {
        var all: CGRect?
        for frame in items.compactMap({ frame(of: $0, layout) }) {
            all = all?.union(frame) ?? frame
        }
        return all
    }

    /// The frontmost thing at a point. `reach` is how near a line a point
    /// must be to count as on it.
    func item(at point: CGPoint, _ layout: BoardLayout, reach: CGFloat) -> String? {
        items.reversed().first { covers($0, point, layout, reach: reach) }?.id
    }

    private func covers(_ item: BoardItem, _ point: CGPoint, _ layout: BoardLayout, reach: CGFloat) -> Bool {
        switch item.kind {
        case .card, .link:
            return frame(of: item, layout)?.contains(point) ?? false
        case .shape(let frame, let shape, _):
            return BoardGeometry.contains(point, in: frame, shape: shape)
        case .arrow:
            guard let ends = ends(of: item, layout) else { return false }
            return BoardGeometry.distance(from: point, toPolyline: [ends.from, ends.to]) <= reach
        case .ink(let points, let width, _):
            return BoardGeometry.distance(from: point, toPolyline: points) <= reach + width / 2
        case .unknown:
            return false
        }
    }

    /// The things a box touches, back to front.
    func items(touching rect: CGRect, _ layout: BoardLayout) -> [String] {
        items.filter { frame(of: $0, layout)?.intersects(rect) ?? false }.map(\.id)
    }

    /// These things, and every other member of each group any of them is in.
    func withGroups(_ ids: Set<String>) -> Set<String> {
        let groups = Set(items.filter { ids.contains($0.id) }.compactMap(\.group))
        guard !groups.isEmpty else { return ids }
        return ids.union(items.filter { $0.group.map(groups.contains) ?? false }.map(\.id))
    }
}

enum BoardGeometry {
    /// Where the line from a thing's middle toward `point` leaves its
    /// outline. Toward its own middle there is no such line: the middle.
    static func edge(of frame: CGRect, shape: BoardShape, toward point: CGPoint) -> CGPoint {
        let middle = CGPoint(x: frame.midX, y: frame.midY)
        let dx = point.x - middle.x
        let dy = point.y - middle.y
        let halfWidth = frame.width / 2
        let halfHeight = frame.height / 2
        guard halfWidth > 0, halfHeight > 0, dx != 0 || dy != 0 else { return middle }
        let reach: CGFloat
        switch shape {
        case .rectangle:
            reach = min(dx == 0 ? .infinity : halfWidth / abs(dx), dy == 0 ? .infinity : halfHeight / abs(dy))
        case .ellipse:
            reach = 1 / (pow(dx / halfWidth, 2) + pow(dy / halfHeight, 2)).squareRoot()
        case .diamond:
            reach = 1 / (abs(dx) / halfWidth + abs(dy) / halfHeight)
        }
        return CGPoint(x: middle.x + dx * reach, y: middle.y + dy * reach)
    }

    /// Whether a point is inside a shape, and not only inside its frame.
    static func contains(_ point: CGPoint, in frame: CGRect, shape: BoardShape) -> Bool {
        guard frame.contains(point), frame.width > 0, frame.height > 0 else { return false }
        let x = (point.x - frame.midX) / (frame.width / 2)
        let y = (point.y - frame.midY) / (frame.height / 2)
        switch shape {
        case .rectangle: return true
        case .ellipse: return x * x + y * y <= 1
        case .diamond: return abs(x) + abs(y) <= 1
        }
    }

    /// How far a point is from the nearest part of a line through `points`.
    static func distance(from point: CGPoint, toPolyline points: [CGPoint]) -> CGFloat {
        guard let first = points.first else { return .infinity }
        guard points.count > 1 else { return hypot(point.x - first.x, point.y - first.y) }
        return zip(points, points.dropFirst()).map { distance(from: point, toSegment: $0, $1) }.min() ?? .infinity
    }

    static func distance(from point: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let length = dx * dx + dy * dy
        guard length > 0 else { return hypot(point.x - a.x, point.y - a.y) }
        let along = min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / length, 0), 1)
        return hypot(point.x - (a.x + along * dx), point.y - (a.y + along * dy))
    }
}
