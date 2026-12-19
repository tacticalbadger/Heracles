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

/// A relationship's curve: a cubic that leaves the edge of one topic
/// nearest the other and reaches the edge of the other nearest the first,
/// bowed to one side so that it never lies along a line between topics.
struct MapCurve: Equatable, Sendable {
    var start: CGPoint, control1: CGPoint, control2: CGPoint, end: CGPoint

    static func relation(from: CGRect, to: CGRect) -> MapCurve {
        // The pair of facing edges that lie further apart, across or
        // down; level with the other topic's middle on each.
        let across = max(to.minX - from.maxX, from.minX - to.maxX)
        let down = max(to.minY - from.maxY, from.minY - to.maxY)
        let start: CGPoint, end: CGPoint
        if across >= down {
            let rightward = to.midX >= from.midX
            start = CGPoint(x: rightward ? from.maxX : from.minX, y: from.midY)
            end = CGPoint(x: rightward ? to.minX : to.maxX, y: to.midY)
        } else {
            let downward = to.midY >= from.midY
            start = CGPoint(x: from.midX, y: downward ? from.maxY : from.minY)
            end = CGPoint(x: to.midX, y: downward ? to.minY : to.maxY)
        }
        let dx = end.x - start.x, dy = end.y - start.y
        let length = hypot(dx, dy)
        // To the left of the way it runs, a quarter of its length, and at
        // least enough to see.
        let normal = length > 0 ? CGPoint(x: dy / length, y: -dx / length) : CGPoint(x: 0, y: -1)
        let bow = max(24, length / 4)
        return MapCurve(start: start,
                        control1: CGPoint(x: start.x + dx / 3 + normal.x * bow, y: start.y + dy / 3 + normal.y * bow),
                        control2: CGPoint(x: start.x + 2 * dx / 3 + normal.x * bow,
                                          y: start.y + 2 * dy / 3 + normal.y * bow),
                        end: end)
    }

    func point(at t: CGFloat) -> CGPoint {
        let u = 1 - t
        let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
        return CGPoint(x: a * start.x + b * control1.x + c * control2.x + d * end.x,
                       y: a * start.y + b * control1.y + c * control2.y + d * end.y)
    }

    /// Where its words go: halfway along it.
    var middle: CGPoint { point(at: 0.5) }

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
    /// near, the smaller, which is inside the other.
    func boundary(at point: CGPoint, within reach: CGFloat) -> String? {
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

/// The way a topic's children run, and so how a gap among them is found and
/// drawn: down a column, along an org chart's row, along a timeline's line,
/// or by their bones' feet along a fishbone's spine.
private enum GapRun {
    case column, row, line, bones
}

extension MindMapDocument {
    /// The relationship nearest the point within `reach` of its curve, of
    /// those both of whose ends show; the later in the document on a tie.
    func relation(at point: CGPoint, in layout: MapLayout, within reach: CGFloat) -> String? {
        var found: (id: String, distance: CGFloat)?
        for relation in relations {
            guard let from = layout.frames[relation.from], let to = layout.frames[relation.to] else { continue }
            let distance = MapCurve.relation(from: from, to: to).distance(to: point)
            if distance <= reach && distance <= (found?.distance ?? .infinity) { found = (relation.id, distance) }
        }
        return found?.id
    }

    /// Where what is dragged would land. `nil` when it cannot be dropped
    /// there.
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

        if !floats, let width = layout.outlineWidth {
            return outlineDrop(at: point, in: layout, width: width, dragged: dragged, takes: takes)
        }
        if let target = layout.order.last(where: { layout.frames[$0]?.contains(point) == true && takes($0) }) {
            return MapDrop(place: .child(of: target, at: nil, side: nil), mark: .onto(target))
        }
        if let gap = nearestGap(to: point, in: layout, reach: reach, size: size, dragged: dragged, takes: takes) {
            return gap
        }
        guard floats else { return nil }
        let frame = CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height)
        return MapDrop(place: .floating(frame.origin), mark: .float(frame))
    }

    /// The gap nearest the point within reach, as `drop` describes it.
    private func nearestGap(to point: CGPoint, in layout: MapLayout, reach: CGFloat, size: CGSize, dragged: Set<String>,
                            takes: (String) -> Bool) -> MapDrop? {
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
            guard let parentFrame = layout.frames[parent], topics[parent]?.folded != true, takes(parent) else { continue }
            let kids = children(of: parent).filter { layout.frames[$0] != nil }
            let twoSided = parent == layout.order.first && structure(of: parent) == .map
            guard !kids.isEmpty || twoSided else { continue }
            let whole = children(of: parent).filter { !dragged.contains($0) }
            let sequence = layout.sequence[parent] ?? .down

            let run: GapRun
            if sequence == .down {
                run = .column
            } else if kids.contains(where: { lineTo[$0]?.kind == .straight }) {
                run = .bones
            } else if kids.contains(where: { lineTo[$0] != nil }) {
                run = .row
            } else {
                run = .line
            }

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
                    case .column: return (extent.minY, extent.maxY)
                    case .row, .line: return (extent.minX, extent.maxX)
                    case .bones:
                        let foot = lineTo[id]?.points.first?.x ?? extent.midX
                        return (foot, foot)
                    }
                }
                let backward = run != .column && sequence == .left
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
                    if members.isEmpty {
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

    /// The line drawn at a gap: across the way the run goes, from where the
    /// leading edge of what is dropped would be. `position` is where the gap
    /// lies along the run, `nan` for a lane with nothing in it, which is
    /// beside its parent.
    private func gapMark(run: GapRun, position: CGFloat, neighbour: String?, parent: CGRect, outward: CGFloat,
                         size: CGSize, layout: MapLayout, lineTo: [String: MapLine]) -> (CGPoint, CGPoint) {
        let frame = neighbour.flatMap { layout.frames[$0] }
        let end = neighbour.flatMap { lineTo[$0]?.points.last }
        switch run {
        case .column:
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
        case .line, .bones:
            // Along a timeline's line or a fishbone's spine, centred on it.
            let x = position.isNaN ? (outward > 0 ? parent.maxX : parent.minX) : position
            return (CGPoint(x: x, y: parent.midY - size.height / 2), CGPoint(x: x, y: parent.midY + size.height / 2))
        }
    }

    /// A drop in the outline. Over a row, its last child. Between rows, in
    /// the gap after the row above the pointer: that row's first child when
    /// the pointer is more than an indent to the right of its leading edge
    /// and it can take children, and otherwise its next sibling, or when it
    /// is the last child of its parent and the pointer is left of its
    /// leading edge, the next sibling of the nearest ancestor up that line
    /// whose leading edge is at or left of the pointer. The mark is a line
    /// across the pane at the gap, from the leading edge the topic would
    /// have.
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
        let next = above + 1 < rows.count ? layout.frames[rows[above + 1]] : nil
        let y = next.map { (frame.maxY + $0.minY) / 2 } ?? frame.maxY + MapMetrics.standard.listRowGap / 2
        let indent = MapMetrics.standard.listIndent
        func remaining(_ parent: String) -> [String] { children(of: parent).filter { !dragged.contains($0) } }

        func firstChild(of id: String, at frame: CGRect) -> MapDrop? {
            guard takes(id) else { return nil }
            let lead = frame.minX + indent
            return MapDrop(place: .child(of: id, at: 0, side: nil), mark: .gap(CGPoint(x: lead, y: y), CGPoint(x: width, y: y)))
        }
        if point.x > frame.minX + indent, let drop = firstChild(of: row, at: frame) { return drop }

        var current = row
        while let parent = topics[current]?.parent, topics[current]?.summary == nil, remaining(parent).last == current,
            point.x < (layout.frames[current]?.minX ?? 0), topics[parent]?.parent != nil, layout.frames[parent] != nil {
            current = parent
        }
        guard let parent = topics[current]?.parent, let currentFrame = layout.frames[current] else {
            return firstChild(of: current, at: layout.frames[current] ?? frame)
        }
        guard takes(parent) else { return nil }
        let whole = remaining(parent)
        let index: Int?
        if let names = topics[current]?.summary {
            index = names.compactMap { whole.firstIndex(of: $0) }.max().map { $0 + 1 }
        } else {
            index = whole.firstIndex(of: current).map { $0 + 1 }
        }
        let side = parent == rootID && isTwoSided ? mainSides[current] : nil
        let lead = currentFrame.minX
        return MapDrop(place: .child(of: parent, at: index, side: side),
                       mark: .gap(CGPoint(x: lead, y: y), CGPoint(x: width, y: y)))
    }
}
