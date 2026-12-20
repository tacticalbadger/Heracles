import CoreGraphics
import Foundation

// What is asked of a finished layout: what is under a point, which topic an
// arrow key goes to, where something dragged would land, and the curve of a
// relationship. All of it is answered from the layout, so that the canvas
// never asks a view.

/// Where something dragged would land, and how the canvas shows it.
struct MapDrop: Equatable, Sendable {
    enum Mark: Equatable, Sendable {
        /// The topic it becomes the last child of, outlined.
        case onto(String)
        /// A line at the gap it goes into, from where its leading edge
        /// would be.
        case gap(CGPoint, CGPoint)
        /// A ghost of it floating there.
        case float(CGRect)
    }

    var place: MapPlace
    var mark: Mark
}

/// A relationship's curve: a cubic from the edge of one topic to the edge
/// of the other. The plain one leaves the edge of one topic nearest the
/// other and reaches the edge of the other nearest the first, bowed to one
/// side so that it never lies along a line between topics. With other
/// topics in the way it may take another way round: see
/// `relation(from:to:avoiding:)`.
struct MapCurve: Equatable, Sendable {
    var start: CGPoint, control1: CGPoint, control2: CGPoint, end: CGPoint

    /// The plain curve: facing edges, bowed a quarter of its length to the
    /// left of the way it runs.
    static func relation(from: CGRect, to: CGRect) -> MapCurve {
        let (start, end) = facingEnds(from: from, to: to)
        return bowed(from: start, to: end, by: 0.25)
    }

    /// The facing edges that lie further apart, across or down; level with
    /// the other topic's middle on each.
    private static func facingEnds(from: CGRect, to: CGRect) -> (CGPoint, CGPoint) {
        let across = max(to.minX - from.maxX, from.minX - to.maxX)
        let down = max(to.minY - from.maxY, from.minY - to.maxY)
        if across >= down {
            let rightward = to.midX >= from.midX
            return (CGPoint(x: rightward ? from.maxX : from.minX, y: from.midY),
                    CGPoint(x: rightward ? to.minX : to.maxX, y: to.midY))
        }
        let downward = to.midY >= from.midY
        return (CGPoint(x: from.midX, y: downward ? from.maxY : from.minY),
                CGPoint(x: to.midX, y: downward ? to.minY : to.maxY))
    }

    /// From `start` to `end`, its controls at a third and two thirds of the
    /// way, moved `share` of its length to the left of the way it runs (to
    /// the right when negative), and at least 24 to see.
    private static func bowed(from start: CGPoint, to end: CGPoint, by share: CGFloat) -> MapCurve {
        let dx = end.x - start.x, dy = end.y - start.y
        let length = hypot(dx, dy)
        let normal = length > 0 ? CGPoint(x: dy / length, y: -dx / length) : CGPoint(x: 0, y: -1)
        let bow = max(24, length * abs(share)) * (share < 0 ? -1 : 1)
        return MapCurve(start: start,
                        control1: CGPoint(x: start.x + dx / 3 + normal.x * bow, y: start.y + dy / 3 + normal.y * bow),
                        control2: CGPoint(x: start.x + 2 * dx / 3 + normal.x * bow,
                                          y: start.y + 2 * dy / 3 + normal.y * bow),
                        end: end)
    }

    /// Every way a relationship may take, in the order they are tried: the
    /// plain curve; the same bowed to the right; each of those bowed half
    /// its length; then four that leave and reach the same edge of both
    /// topics (left, right, top and bottom), their controls beyond the
    /// further of the two edges by 40 or a third of the distance between
    /// the ends, whichever is more.
    static func relationWays(from: CGRect, to: CGRect) -> [MapCurve] {
        let (start, end) = facingEnds(from: from, to: to)
        var ways = [0.25, -0.25, 0.5, -0.5].map { bowed(from: start, to: end, by: $0) }
        func sameEdge(_ one: CGPoint, _ other: CGPoint, out: (CGFloat) -> (CGPoint, CGPoint)) -> MapCurve {
            let reach = max(40, hypot(other.x - one.x, other.y - one.y) / 3)
            let (c1, c2) = out(reach)
            return MapCurve(start: one, control1: c1, control2: c2, end: other)
        }
        let left = (CGPoint(x: from.minX, y: from.midY), CGPoint(x: to.minX, y: to.midY))
        ways.append(sameEdge(left.0, left.1) { reach in
            let x = min(from.minX, to.minX) - reach
            return (CGPoint(x: x, y: left.0.y), CGPoint(x: x, y: left.1.y))
        })
        let right = (CGPoint(x: from.maxX, y: from.midY), CGPoint(x: to.maxX, y: to.midY))
        ways.append(sameEdge(right.0, right.1) { reach in
            let x = max(from.maxX, to.maxX) + reach
            return (CGPoint(x: x, y: right.0.y), CGPoint(x: x, y: right.1.y))
        })
        let top = (CGPoint(x: from.midX, y: from.minY), CGPoint(x: to.midX, y: to.minY))
        ways.append(sameEdge(top.0, top.1) { reach in
            let y = min(from.minY, to.minY) - reach
            return (CGPoint(x: top.0.x, y: y), CGPoint(x: top.1.x, y: y))
        })
        let bottom = (CGPoint(x: from.midX, y: from.maxY), CGPoint(x: to.midX, y: to.maxY))
        ways.append(sameEdge(bottom.0, bottom.1) { reach in
            let y = max(from.maxY, to.maxY) + reach
            return (CGPoint(x: bottom.0.x, y: y), CGPoint(x: bottom.1.x, y: y))
        })
        return ways
    }

    /// The points a curve is tried at: 48 along it, its ends left out.
    static let samples = 48

    /// The box of its four points, which holds the whole curve.
    var hull: CGRect {
        let points = [start, control1, control2, end]
        let low = CGPoint(x: points.map(\.x).min() ?? 0, y: points.map(\.y).min() ?? 0)
        let high = CGPoint(x: points.map(\.x).max() ?? 0, y: points.map(\.y).max() ?? 0)
        return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }

    /// How many of `frames` it crosses, counting no further than `limit`.
    /// The curve is taken as the straight pieces between its ends and 48
    /// points along it, and a frame is crossed when a piece passes through
    /// it: points alone, a long curve's 20 or more apart, can step over a
    /// topic one line high. Only frames that meet its hull are tried, and
    /// then only against the runs of pieces whose box they meet.
    func crossings(of frames: [CGRect], upTo limit: Int = .max, passingOver ends: (CGRect, CGRect)? = nil) -> Int {
        // Grown by 1, so that a box with no width or height still meets.
        let hull = hull.insetBy(dx: -1, dy: -1)
        var points: [CGPoint] = [start]
        points.reserveCapacity(Self.samples + 2)
        for step in 1...Self.samples { points.append(point(at: CGFloat(step) / CGFloat(Self.samples + 1))) }
        points.append(end)
        // Runs of six pieces, each with the box round it.
        let runs: [(box: CGRect, first: Int, last: Int)] = stride(from: 0, to: points.count - 1, by: 6).map { first in
            let last = min(first + 6, points.count - 1)
            var box = CGRect(origin: points[first], size: .zero)
            for point in points[first...last] { box = box.union(CGRect(origin: point, size: .zero)) }
            return (box.insetBy(dx: -1, dy: -1), first, last)
        }
        var count = 0
        for frame in frames where frame.intersects(hull) {
            if let ends, frame == ends.0 || frame == ends.1 { continue }
            let crossed = runs.contains { run in
                frame.intersects(run.box)
                    && (run.first..<run.last).contains { Self.segment(points[$0], points[$0 + 1], passesThrough: frame) }
            }
            if crossed {
                count += 1
                if count >= limit { return count }
            }
        }
        return count
    }

    /// Whether the straight piece from `one` to `two` has any part inside
    /// `frame`, by clipping it to the frame (Liang and Barsky's way).
    static func segment(_ one: CGPoint, _ two: CGPoint, passesThrough frame: CGRect) -> Bool {
        let dx = two.x - one.x, dy = two.y - one.y
        var low: CGFloat = 0, high: CGFloat = 1
        for (p, q) in [(-dx, one.x - frame.minX), (dx, frame.maxX - one.x), (-dy, one.y - frame.minY), (dy, frame.maxY - one.y)] {
            if p == 0 {
                if q < 0 { return false }
            } else {
                let r = q / p
                if p < 0 { low = max(low, r) } else { high = min(high, r) }
                if low > high { return false }
            }
        }
        // Inside, and not only along an edge or at a corner.
        let middle = CGPoint(x: one.x + dx * (low + high) / 2, y: one.y + dy * (low + high) / 2)
        return high > low && frame.insetBy(dx: 0.01, dy: 0.01).contains(middle) || frame.contains(one) && frame.contains(two)
    }

    /// The way between topics at `from` and `to` that crosses the fewest of
    /// `others`, the frames of the other topics: the first of
    /// `relationWays` that crosses none, or else the first that crosses the
    /// fewest. With nothing in the way it is the plain curve.
    static func relation(from: CGRect, to: CGRect, avoiding others: [CGRect]) -> MapCurve {
        route(from: from, to: to, among: others).curve
    }

    /// The way `relation(from:to:avoiding:)` takes, and whether it is the
    /// plain curve. `frames` may hold the two ends' own, which are passed
    /// over, so that one list of every topic serves every relationship.
    static func route(from: CGRect, to: CGRect, among frames: [CGRect]) -> (curve: MapCurve, isPlain: Bool) {
        var best: (curve: MapCurve, count: Int, index: Int)?
        for (index, way) in relationWays(from: from, to: to).enumerated() {
            let count = way.crossings(of: frames, upTo: best?.count ?? .max, passingOver: (from, to))
            if count == 0 { return (way, index == 0) }
            if count < (best?.count ?? .max) { best = (way, count, index) }
        }
        guard let best else { return (relation(from: from, to: to), true) }
        return (best.curve, best.index == 0)
    }

    func point(at t: CGFloat) -> CGPoint {
        let u = 1 - t
        let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
        return CGPoint(x: a * start.x + b * control1.x + c * control2.x + d * end.x,
                       y: a * start.y + b * control1.y + c * control2.y + d * end.y)
    }

    /// Halfway along it.
    var middle: CGPoint { point(at: 0.5) }

    /// The box of words of `size` centred on the curve at `t`.
    func wordsBox(at t: CGFloat, size: CGSize) -> CGRect {
        let centre = point(at: t)
        return CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
    }

    /// The distance from a point to the curve, measured against it in 48
    /// straight pieces.
    func distance(to point: CGPoint) -> CGFloat {
        let steps = 48
        var nearest = CGFloat.infinity
        var previous = start
        for step in 1...steps {
            let next = self.point(at: CGFloat(step) / CGFloat(steps))
            nearest = min(nearest, MapLayout.distance(from: point, toSegment: previous, next))
            previous = next
        }
        return nearest
    }
}

extension MapLayout {
    /// The places along a relationship's curve its words are tried at,
    /// nearest the middle first.
    static let relationWordsPlaces: [CGFloat] = [0.5, 0.4, 0.6, 0.3, 0.7, 0.2, 0.8]

    /// Where along `curve` words of `size` go: the first of the places tried
    /// at which their box, grown by 2, crosses no topic's frame and no fold
    /// dot, and the middle if none is clear. A fold dot is taken as wide as
    /// a folded topic's count of two figures (`foldCountHalfWidth`). Everything is tried: with a
    /// few relationships on a map of thousands of topics that is still
    /// cheap. A layout with more relationships showing than it routes
    /// (`relationsArePlain`) puts every one's words at the middle.
    func wordsFraction(on curve: MapCurve, size: CGSize) -> CGFloat {
        // With more relationships than are routed, the middle, untried.
        guard !relationsArePlain else { return 0.5 }
        // Only what lies near the curve can be under its words.
        let near = curve.hull.insetBy(dx: -size.width / 2 - 2, dy: -size.height / 2 - 2)
        let radius = MapMetrics.standard.foldDotRadius
        let half = MapMetrics.standard.foldCountHalfWidth
        let obstacles = frames.values.filter { $0.intersects(near) }
            + toggles.values.map { CGRect(x: $0.x - half, y: $0.y - radius, width: 2 * half, height: 2 * radius) }
                .filter { $0.intersects(near) }
        return Self.relationWordsPlaces.first { t in
            let box = curve.wordsBox(at: t, size: size).insetBy(dx: -2, dy: -2)
            return !obstacles.contains { $0.intersects(box) }
        } ?? 0.5
    }

    /// The box a relationship's words of `size` are drawn and clicked in,
    /// on its curve as this layout has it. `nil` when an end does not show.
    func wordsBox(of relation: MapRelation, size: CGSize) -> CGRect? {
        if let kept = words[relation.id] { return kept.box }
        guard let curve = curve(of: relation) else { return nil }
        return curve.wordsBox(at: wordsFraction(on: curve, size: size), size: size)
    }

    static func distance(from point: CGPoint, toSegment one: CGPoint, _ two: CGPoint) -> CGFloat {
        let dx = two.x - one.x, dy = two.y - one.y
        let length = dx * dx + dy * dy
        let t = length == 0 ? 0 : max(0, min(1, ((point.x - one.x) * dx + (point.y - one.y) * dy) / length))
        return hypot(point.x - (one.x + t * dx), point.y - (one.y + t * dy))
    }

    /// The last topic in `order` whose frame holds the point: floating
    /// topics come later, so they win where they lie over the map.
    func topic(at point: CGPoint) -> String? {
        order.last { frames[$0]?.contains(point) == true }
    }

    /// The fold dot nearest the point within `reach` of its middle, the
    /// later on a tie.
    func toggle(at point: CGPoint, within reach: CGFloat) -> String? {
        var found: (id: String, distance: CGFloat)?
        for id in order {
            guard let middle = toggles[id] else { continue }
            let distance = hypot(point.x - middle.x, point.y - middle.y)
            if distance <= reach && distance <= (found?.distance ?? .infinity) { found = (id, distance) }
        }
        return found?.id
    }

    /// The boundary whose edge is nearest the point, within `reach` of it on
    /// either side, or whose title's strip at its top holds it. Of two as
    /// near, the smaller, which is inside the other. None in the outline,
    /// which draws no boundaries.
    func boundary(at point: CGPoint, within reach: CGFloat) -> String? {
        guard !isOutline else { return nil }
        var found: (id: String, distance: CGFloat, area: CGFloat)?
        for (id, frame) in boundaries.sorted(by: { $0.key < $1.key }) {
            var distance: CGFloat
            if frame.contains(point) {
                distance = min(point.x - frame.minX, frame.maxX - point.x, point.y - frame.minY, frame.maxY - point.y)
                if titledBoundaries.contains(id) && point.y < frame.minY + MapMetrics.standard.boundaryTitleSpace {
                    distance = 0
                }
            } else {
                let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
                let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
                distance = hypot(dx, dy)
            }
            guard distance <= reach else { continue }
            let area = frame.width * frame.height
            if let best = found, best.distance < distance || (best.distance == distance && best.area <= area) { continue }
            found = (id, distance, area)
        }
        return found?.id
    }

    /// The topics whose frames meet the box, as the whiteboard selects.
    func topics(in box: CGRect) -> Set<String> {
        Set(frames.filter { $0.value.intersects(box) }.keys)
    }

    /// What an arrow key goes to: of the topics whose middle lies further
    /// that way than this one's by more than 1, the one with the least
    /// distance along the way plus twice the distance across it, the first
    /// in reading order on a tie.
    func nearest(from id: String, toward way: MapGrowth) -> String? {
        guard let origin = frames[id] else { return nil }
        var found: (id: String, score: CGFloat)?
        for other in order where other != id {
            guard let frame = frames[other] else { continue }
            let dx = frame.midX - origin.midX, dy = frame.midY - origin.midY
            let along: CGFloat, across: CGFloat
            switch way {
            case .right: (along, across) = (dx, abs(dy))
            case .left: (along, across) = (-dx, abs(dy))
            case .down: (along, across) = (dy, abs(dx))
            case .up: (along, across) = (-dy, abs(dx))
            }
            guard along > 1 else { continue }
            let score = along + 2 * across
            if score < (found?.score ?? .infinity) { found = (other, score) }
        }
        return found?.id
    }
}

extension MindMapDocument {
    /// The relationship nearest the point within `reach` of its curve, of
    /// those both of whose ends show; the later in the document on a tie.
    /// A point on a relationship's words, whose size `words` gives, is on
    /// it. None in the outline, which draws no relationships.
    func relation(at point: CGPoint, in layout: MapLayout, within reach: CGFloat,
                  words: (MapRelation) -> CGSize? = { _ in nil }) -> String? {
        guard !layout.isOutline else { return nil }
        var found: (id: String, distance: CGFloat)?
        for relation in relations {
            guard let curve = layout.curve(of: relation) else { continue }
            var distance = curve.distance(to: point)
            if distance > 0, let box = layout.words[relation.id]?.box ?? words(relation).flatMap({ layout.wordsBox(of: relation, size: $0) }),
                box.contains(point) {
                distance = 0
            }
            if distance <= reach && distance <= (found?.distance ?? .infinity) { found = (relation.id, distance) }
        }
        return found?.id
    }

    /// Where what is dragged would land. `nil` when it cannot be dropped
    /// there, and over a topic that is dragged or under what is dragged.
    ///
    /// Over a topic that is not dragged or under what is dragged, it
    /// becomes that topic's last child. Else it goes into the nearest gap
    /// within `reach`: before each child of a topic whose children show,
    /// and after the last, counted without what is dragged, each side of a
    /// map's centre with its side. A gap where dragged topics sit lies over
    /// them, so that a branch put down where it was stays there. Else, when
    /// `floats`, it floats with a frame of `size` centred on the point. In
    /// the outline, with `floats` false, it goes by rows instead. With `ids`
    /// empty it answers for something new: a note or a picture being
    /// dropped. Nothing given is a place `move` would refuse.
    func drop(of ids: Set<String>, at point: CGPoint, in layout: MapLayout, reach: CGFloat, size: CGSize,
              floats: Bool = true) -> MapDrop? {
        let roots = roots(of: ids.subtracting([rootID]))
        guard ids.isEmpty || !roots.isEmpty else { return nil }
        // As `move` measures it: a summary all of whose topics go travels
        // with them.
        let going = roots + summariesWhollyIn(Set(roots)).filter { !roots.contains($0) }
        var dragged = Set(going)
        for id in going { dragged.formUnion(descendants(of: id)) }
        let heights = going.isEmpty ? [0] : going.map { height(of: $0) }
        func takes(_ parent: String) -> Bool {
            !dragged.contains(parent) && fits(heights, at: .child(of: parent, at: nil, side: nil), outside: Set(going))
        }

        // Over itself, a branch lands nowhere: not in a gap that happens to
        // be near, and not floating.
        if !dragged.isEmpty, dragged.contains(where: { layout.frames[$0]?.contains(point) == true }) { return nil }
        if !floats && layout.isOutline {
            return outlineDrop(at: point, in: layout, width: layout.outlineWidth ?? 0, dragged: dragged, takes: takes)
        }
        if let target = layout.order.last(where: { layout.frames[$0]?.contains(point) == true && takes($0) }) {
            return MapDrop(place: .child(of: target, at: nil, side: nil), mark: .onto(target))
        }
        if let gap = nearestGap(to: point, in: layout, reach: reach, size: size, moving: roots, dragged: dragged,
                                takes: takes) {
            return gap
        }
        guard floats else { return nil }
        let frame = CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height)
        return MapDrop(place: .floating(frame.origin), mark: .float(frame))
    }

    /// The gap nearest the point within reach, as `drop` describes it.
    /// `moving` are the roots of what is dragged.
    private func nearestGap(to point: CGPoint, in layout: MapLayout, reach: CGFloat, size: CGSize, moving: [String],
                            dragged: Set<String>, takes: (String) -> Bool) -> MapDrop? {
        // Each showing topic's frame together with everything under it that
        // shows, worked out once from the bottom up: `order` puts every
        // topic after its parent.
        var extents: [String: CGRect] = [:]
        for id in layout.order.reversed() {
            guard let frame = layout.frames[id] else { continue }
            let extent = (extents[id] ?? frame).union(frame)
            extents[id] = extent
            if let parent = topics[id]?.parent { extents[parent] = (extents[parent] ?? extent).union(extent) }
        }
        var lineTo: [String: MapLine] = [:]
        for line in layout.lines {
            if let topic = line.topic { lineTo[topic] = line }
        }
        let sides = isTwoSided ? mainSides : [:]
        var best: (drop: MapDrop, distance: CGFloat)?

        for parent in layout.order {
            // The cheap questions first: whether its children show, and
            // only then whether it may take what is dragged.
            guard let parentFrame = layout.frames[parent], topics[parent]?.folded != true else { continue }
            let all = children(of: parent)
            let kids = all.filter { layout.frames[$0] != nil }
            let twoSided = parent == layout.order.first && structure(of: parent) == .map
            guard !kids.isEmpty || twoSided, takes(parent) else { continue }
            let whole = all.filter { !dragged.contains($0) }
            let sequence = layout.sequence[parent] ?? .down
            let run = layout.runs[parent] ?? .column

            var lanes: [(side: MapSide?, kids: [String], outward: CGFloat)]
            if twoSided {
                func isRight(_ id: String) -> Bool {
                    if parent == rootID, let side = sides[id] { return side == .right }
                    return (layout.frames[id]?.midX ?? 0) >= parentFrame.midX
                }
                let label = parent == rootID
                lanes = [(label ? .right : nil, kids.filter(isRight), 1), (label ? .left : nil, kids.filter { !isRight($0) }, -1)]
            } else {
                lanes = [(nil, kids, sequence == .left ? -1 : 1)]
            }

            for lane in lanes {
                let members = lane.kids.filter { !dragged.contains($0) }
                // Where along the run each child lies: its extent, or for a
                // bone its foot, as a span along the way the run goes.
                func span(_ id: String) -> (low: CGFloat, high: CGFloat) {
                    let extent = extents[id] ?? .zero
                    switch run {
                    case .column, .list: return (extent.minY, extent.maxY)
                    case .row, .timeline: return (extent.minX, extent.maxX)
                    case .bones:
                        let foot = lineTo[id]?.points.first?.x ?? extent.midX
                        return (foot, foot)
                    }
                }
                let backward = (run == .timeline || run == .bones) && sequence == .left
                let margin: CGFloat = run == .bones ? MapMetrics.standard.fishboneBoneGap / 2 : 5
                // The dragged children lying in each gap, by the gap.
                var between: [[String]] = Array(repeating: [], count: members.count + 1)
                var at = 0
                for kid in lane.kids {
                    if dragged.contains(kid) { between[at].append(kid) } else { at += 1 }
                }

                for index in 0...members.count {
                    if members.isEmpty && between[0].isEmpty && !twoSided { continue }
                    let position: CGFloat
                    if !between[index].isEmpty {
                        let spans = between[index].map(span)
                        position = ((spans.map(\.low).min() ?? 0) + (spans.map(\.high).max() ?? 0)) / 2
                    } else if members.isEmpty {
                        position = .nan
                    } else if index == 0 {
                        let first = span(members[0])
                        position = backward ? first.high + margin : first.low - margin
                    } else if index == members.count {
                        let last = span(members[index - 1])
                        position = backward ? last.low - margin : last.high + margin
                    } else {
                        let one = span(members[index - 1]), other = span(members[index])
                        position = backward ? (one.low + other.high) / 2 : (one.high + other.low) / 2
                    }
                    let neighbour = members.isEmpty ? between[index].first : members[min(index, members.count - 1)]
                    let mark = gapMark(run: run, position: position, neighbour: neighbour, parent: parentFrame,
                                       outward: lane.outward, size: size, layout: layout, lineTo: lineTo)
                    let distance = MapLayout.distance(from: point, toSegment: mark.0, mark.1)
                    guard distance <= reach, distance < (best?.distance ?? .infinity) else { continue }
                    let place: Int?
                    if let home = homeIndex(of: moving, sitting: between[index], among: all, dragged: dragged) {
                        place = home
                    } else if members.isEmpty {
                        place = nil
                    } else if index < members.count {
                        place = whole.firstIndex(of: members[index])
                    } else {
                        place = whole.firstIndex(of: members[index - 1]).map { $0 + 1 }
                    }
                    let drop = MapDrop(place: .child(of: parent, at: place, side: lane.side), mark: .gap(mark.0, mark.1))
                    best = (drop, distance)
                }
            }
        }
        return best?.drop
    }

    /// The place, counted without what is dragged, of a gap that what is
    /// dragged already sits in: every root of it lies there, one after
    /// another among all its parent's children. Put back there, it is left
    /// exactly where it is. On a map with two sides the next topic on its
    /// side may lie further on in the whole list, past topics on the other
    /// side, and so the gap's usual place would move it among them. `nil`
    /// for any other gap.
    private func homeIndex(of moving: [String], sitting: [String], among all: [String], dragged: Set<String>) -> Int? {
        guard !moving.isEmpty, !sitting.isEmpty, Set(moving).isSubset(of: sitting),
            let first = moving.compactMap({ all.firstIndex(of: $0) }).min()
        else { return nil }
        let places = moving.compactMap { all.firstIndex(of: $0) }.sorted()
        guard places.count == moving.count, places.last == first + moving.count - 1 else { return nil }
        return all[..<first].filter { !dragged.contains($0) }.count
    }

    /// The line drawn at a gap: across the way the run goes, from where the
    /// leading edge of what is dropped would be. `position` is where the gap
    /// lies along the run, `nan` for a lane with nothing in it, which is
    /// beside its parent.
    private func gapMark(run: MapRun, position: CGFloat, neighbour: String?, parent: CGRect, outward: CGFloat,
                         size: CGSize, layout: MapLayout, lineTo: [String: MapLine]) -> (CGPoint, CGPoint) {
        let frame = neighbour.flatMap { layout.frames[$0] }
        let end = neighbour.flatMap { lineTo[$0]?.points.last }
        switch run {
        case .column, .list:
            guard let frame, !position.isNaN else {
                // An empty side of a map: where a main topic's edge would be.
                let gap = MapMetrics.standard.centreGap
                let lead = outward > 0 ? parent.maxX + gap : parent.minX - gap
                return (CGPoint(x: lead, y: parent.midY), CGPoint(x: lead + outward * size.width, y: parent.midY))
            }
            let lead = end?.x ?? (outward > 0 ? frame.minX : frame.maxX)
            let sign: CGFloat = abs(lead - frame.minX) <= abs(lead - frame.maxX) ? 1 : -1
            return (CGPoint(x: lead, y: position), CGPoint(x: lead + sign * size.width, y: position))
        case .row:
            let lead = end?.y ?? frame?.minY ?? parent.maxY
            let x = position.isNaN ? parent.midX : position
            return (CGPoint(x: x, y: lead), CGPoint(x: x, y: lead + size.height))
        case .timeline, .bones:
            // Along a timeline's line or a fishbone's spine, centred on it.
            let x = position.isNaN ? (outward > 0 ? parent.maxX : parent.minX) : position
            return (CGPoint(x: x, y: parent.midY - size.height / 2), CGPoint(x: x, y: parent.midY + size.height / 2))
        }
    }

    /// A drop in the outline. Over a row, its last child. Between rows, in
    /// the gap after the row above the pointer, and always at the place that
    /// puts it in that gap, where its mark is:
    /// - under a row whose own rows follow it, that row's first child;
    /// - under a row with nothing showing under it, its first child when the
    ///   pointer is more than an indent right of its leading edge and it can
    ///   take children, and otherwise its next sibling; with the pointer left
    ///   of its leading edge, the next sibling of an ancestor, climbing only
    ///   while the row is the last of that ancestor's branch and no summary's
    ///   row of the ancestor's parent comes next, and stopping at the first
    ///   whose leading edge is at or left of the pointer. Where a summary's
    ///   row comes next, a next sibling would land after it, and so the gap
    ///   is the row's first child.
    /// Above the first row is no place. The mark is a line across the pane at
    /// the gap, from the leading edge the topic would have.
    private func outlineDrop(at point: CGPoint, in layout: MapLayout, width: CGFloat, dragged: Set<String>,
                             takes: (String) -> Bool) -> MapDrop? {
        let rows = layout.order.filter { layout.frames[$0] != nil && !dragged.contains($0) }
        if let row = rows.last(where: { id in
            layout.frames[id].map { $0.minY <= point.y && point.y < $0.maxY } == true
        }) {
            return takes(row) ? MapDrop(place: .child(of: row, at: nil, side: nil), mark: .onto(row)) : nil
        }
        guard let above = rows.lastIndex(where: { (layout.frames[$0]?.maxY ?? .infinity) <= point.y }),
            let frame = layout.frames[rows[above]]
        else { return nil }
        let row = rows[above]
        let nextRow = above + 1 < rows.count ? rows[above + 1] : nil
        let next = nextRow.flatMap { layout.frames[$0] }
        let y = next.map { (frame.maxY + $0.minY) / 2 } ?? frame.maxY + MapMetrics.standard.listRowGap / 2
        let indent = MapMetrics.standard.listIndent
        func gap(from lead: CGFloat) -> MapDrop.Mark { .gap(CGPoint(x: lead, y: y), CGPoint(x: width, y: y)) }

        func firstChild() -> MapDrop? {
            takes(row) ? MapDrop(place: .child(of: row, at: 0, side: nil), mark: gap(from: frame.minX + indent)) : nil
        }
        // Its own rows follow it: the gap is before the first of them.
        if let nextRow, ancestors(of: nextRow).contains(row) { return firstChild() }
        if point.x > frame.minX + indent, takes(row) { return firstChild() }

        // Whether a topic put after `id` among its siblings lands directly
        // under `row`: the next row is not in `id`'s branch, nor a summary's
        // row of `id`'s parent, which would come before it.
        func endsWith(_ id: String) -> Bool {
            guard let parent = topics[id]?.parent, layout.frames[parent] != nil else { return false }
            guard let nextRow else { return true }
            if nextRow == id || ancestors(of: nextRow).contains(id) { return false }
            return !(topics[nextRow]?.summary != nil && topics[nextRow]?.parent == parent)
        }
        guard endsWith(row) else { return firstChild() }
        var current = row
        while point.x < (layout.frames[current]?.minX ?? 0), let parent = topics[current]?.parent, endsWith(parent) {
            current = parent
        }
        guard let parent = topics[current]?.parent, let currentFrame = layout.frames[current], takes(parent) else {
            return nil
        }
        let whole = children(of: parent).filter { !dragged.contains($0) }
        let index: Int?
        if let names = topics[current]?.summary {
            index = names.compactMap { whole.firstIndex(of: $0) }.max().map { $0 + 1 }
        } else {
            index = whole.firstIndex(of: current).map { $0 + 1 }
        }
        let side = parent == rootID && isTwoSided ? mainSides[current] : nil
        return MapDrop(place: .child(of: parent, at: index, side: side), mark: gap(from: currentFrame.minX))
    }
}
