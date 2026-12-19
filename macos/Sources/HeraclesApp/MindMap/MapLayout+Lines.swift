import CoreGraphics
import Foundation

// The shapes that lay their children along a line, a timeline and a
// fishbone, the bone a fishbone's child stands at the end of, and the
// outline, which is not a shape but rows.
//
// A timeline and a fishbone work out where things go forward, away from
// their topic, with the line at height 0, and then turn the block end to
// end when they grow left, so that each is written once for both ways.

extension MapLayout {
    /// Rects worked out forward, made a block: shifted so that its top left
    /// is (0, 0), and turned end to end for a shape that grows left.
    fileprivate struct Forward {
        var bounds: CGRect
        var direction: Direction

        var size: CGSize { bounds.size }

        func rect(_ rect: CGRect) -> CGRect {
            let x = direction == .left ? bounds.maxX - rect.maxX : rect.minX - bounds.minX
            return CGRect(x: x, y: rect.minY - bounds.minY, width: rect.width, height: rect.height)
        }

        func point(_ point: CGPoint) -> CGPoint {
            CGPoint(x: direction == .left ? bounds.maxX - point.x : point.x - bounds.minX, y: point.y - bounds.minY)
        }
    }

    /// How far a bone runs forward for each point it rises: the bones
    /// slant away from the fishbone's topic at 60 degrees.
    fileprivate static func slant(_ metrics: MapMetrics) -> CGFloat {
        1 / tan(metrics.fishboneAngle * .pi / 180)
    }

    /// Where the line meets a piece, in its block: the anchor it gives, or
    /// for a piece with none, the middle of its topic's edge toward the
    /// topic the line comes from.
    fileprivate static func meeting(_ piece: Extent, _ direction: Direction) -> CGPoint {
        if let anchor = piece.anchor { return anchor }
        let frame = piece.frame ?? CGRect(origin: .zero, size: piece.size)
        return CGPoint(x: direction == .left ? frame.maxX : frame.minX, y: frame.midY)
    }

    /// The same, forward from the block's edge toward that topic.
    fileprivate static func forwardMeeting(_ piece: Extent, _ direction: Direction) -> CGPoint {
        let anchor = meeting(piece, direction)
        return CGPoint(x: direction == .left ? piece.size.width - anchor.x : anchor.x, y: anchor.y)
    }

    // MARK: Timeline

    /// The topic at the left, a line from the middle of its right edge, and
    /// its children along the line, 32 apart, each with its own frame
    /// centred on the line and its topics in a list below it (the first,
    /// third, … child) or above it (the second, fourth, …). The children
    /// stand on the line, which runs to the last of them, and have no line
    /// of their own. Growing left is growing right turned end to end.
    struct TimelineShape: Shape {
        var direction: Direction
        var growth: MapGrowth { direction.growth }
        var sequence: MapGrowth { direction.growth }
        var runKind: MapRun { .timeline }
        var lanes: Int { 1 }

        func direction(ofLane lane: Int) -> Direction { direction }

        /// A group's run lies along the line like the rest, and a summary's
        /// bracket is above it.
        func stacking(ofLane lane: Int, _ context: ShapeContext) -> Stacking {
            Stacking(gap: context.metrics.timelineColumnGap, away: .up)
        }

        /// A summary's topic is over its bracket, above the line, and so
        /// its own topics are a list that grows up.
        func parent(ofChild index: Int?, inLane lane: Int) -> Parent {
            .slot(above: index.map { $0 % 2 == 1 } ?? true, direction)
        }

        func handedDown(_ structure: MapStructure) -> MapStructure { .tree }

        /// Each piece forward from `start`, the line at height 0.
        private func along(_ pieces: [Extent], from start: CGFloat, _ context: ShapeContext) -> [CGRect] {
            var x = start
            return pieces.map { piece in
                let meeting = MapLayout.forwardMeeting(piece, direction)
                let rect = CGRect(x: x, y: -meeting.y, width: piece.size.width, height: piece.size.height)
                x += piece.size.width + context.metrics.timelineColumnGap
                return rect
            }
        }

        func arrange(own: CGSize, lanes: [[Extent]], _ context: ShapeContext) -> Arrangement {
            let pieces = lanes.first ?? []
            guard !pieces.isEmpty else {
                return Arrangement(size: own, frame: CGRect(origin: .zero, size: own), places: [[]])
            }
            let head = CGRect(x: 0, y: -own.height / 2, width: own.width, height: own.height)
            let rects = along(pieces, from: own.width + context.metrics.timelineColumnGap, context)
            let made = Forward(bounds: rects.reduce(head) { $0.union($1) }, direction: direction)
            return Arrangement(size: made.size, frame: made.rect(head), places: [rects.map { made.rect($0).origin }])
        }

        func run(_ pieces: [Extent], lane: Int, _ context: ShapeContext) -> Run {
            let rects = along(pieces, from: 0, context)
            guard let first = rects.first, let last = rects.last, let piece = pieces.last else {
                return Run(size: .zero, places: [], anchor: nil)
            }
            let made = Forward(bounds: rects.reduce(first) { $0.union($1) }, direction: direction)
            let meeting = MapLayout.forwardMeeting(piece, direction)
            return Run(size: made.size, places: rects.map { made.rect($0).origin },
                       anchor: made.point(CGPoint(x: last.minX + meeting.x, y: 0)))
        }

        func lines(frame: CGRect, lanes: [[Extent]], places: [[CGPoint]], _ context: ShapeContext) -> [MapLine] {
            guard let piece = lanes.first?.last, let place = places.first?.last else { return [] }
            let anchor = MapLayout.meeting(piece, direction)
            let start = CGPoint(x: direction == .left ? frame.minX : frame.maxX, y: frame.midY)
            let end = CGPoint(x: place.x + anchor.x, y: place.y + anchor.y)
            return [MapLine(topic: nil, kind: .straight, points: [start, end], growth: direction.growth)]
        }

        func line(from parent: CGRect, to child: CGRect, child id: String, lane: Int, _ context: ShapeContext) -> MapLine? {
            nil
        }
    }

    // MARK: Fishbone

    /// The topic at the left, a spine from the middle of its right edge,
    /// and its children on bones, the first above the spine and the next
    /// below in turn, each bone leaving the spine at 60 degrees away from
    /// the topic with its child at its far end. Bones on one side keep 28
    /// clear of each other, and no bone starts before the one before it.
    /// The spine runs to the foot of the last bone. Growing left is growing
    /// right turned end to end.
    struct FishboneShape: Shape {
        var direction: Direction
        var growth: MapGrowth { direction.growth }
        var sequence: MapGrowth { direction.growth }
        var runKind: MapRun { .bones }
        var lanes: Int { 1 }

        func direction(ofLane lane: Int) -> Direction { direction }

        /// A summary's bracket is above its run.
        func stacking(ofLane lane: Int, _ context: ShapeContext) -> Stacking {
            Stacking(gap: context.metrics.fishboneBoneGap, away: .up)
        }

        /// A summary's topic is over its bracket, a tree of its own.
        func parent(ofChild index: Int?, inLane lane: Int) -> Parent {
            guard let index else { return .side(direction) }
            return .bone(above: index % 2 == 0, direction)
        }

        func handedDown(_ structure: MapStructure) -> MapStructure { .right }

        func arrange(own: CGSize, lanes: [[Extent]], _ context: ShapeContext) -> Arrangement {
            let pieces = lanes.first ?? []
            guard !pieces.isEmpty else {
                return Arrangement(size: own, frame: CGRect(origin: .zero, size: own), places: [[]])
            }
            let head = CGRect(x: 0, y: -own.height / 2, width: own.width, height: own.height)
            let placed = Bones.place(pieces, from: own.width + context.metrics.fishboneBoneGap, direction, context.metrics)
            let made = Forward(bounds: placed.rects.reduce(head) { $0.union($1) }, direction: direction)
            return Arrangement(size: made.size, frame: made.rect(head), places: [placed.rects.map { made.rect($0).origin }])
        }

        func run(_ pieces: [Extent], lane: Int, _ context: ShapeContext) -> Run {
            let placed = Bones.place(pieces, from: 0, direction, context.metrics)
            guard let first = placed.rects.first, let foot = placed.feet.last else {
                return Run(size: .zero, places: [], anchor: nil)
            }
            let made = Forward(bounds: placed.rects.reduce(first) { $0.union($1) }, direction: direction)
            return Run(size: made.size, places: placed.rects.map { made.rect($0).origin },
                       anchor: made.point(CGPoint(x: foot, y: 0)))
        }

        func lines(frame: CGRect, lanes: [[Extent]], places: [[CGPoint]], _ context: ShapeContext) -> [MapLine] {
            guard let anchor = lanes.first?.last?.anchor, let place = places.first?.last else { return [] }
            let start = CGPoint(x: direction == .left ? frame.minX : frame.maxX, y: frame.midY)
            let end = CGPoint(x: place.x + anchor.x, y: place.y + anchor.y)
            return [MapLine(topic: nil, kind: .straight, points: [start, end], growth: direction.growth)]
        }

        /// The bone: from the spine at the topic's middle height to the
        /// middle of the child's edge toward it.
        func line(from parent: CGRect, to child: CGRect, child id: String, lane: Int, _ context: ShapeContext) -> MapLine? {
            let above = child.maxY <= parent.midY
            let tip = CGPoint(x: child.midX, y: above ? child.maxY : child.minY)
            let back = MapLayout.slant(context.metrics) * abs(tip.y - parent.midY)
            let foot = CGPoint(x: direction == .left ? tip.x + back : tip.x - back, y: parent.midY)
            return MapLine(topic: id, kind: .straight, points: [foot, tip], growth: above ? .up : .down)
        }
    }

    /// A fishbone's child at the end of its bone, the middle of its edge
    /// toward the spine on the bone's tip, and its own topics as rows along
    /// the bone between the spine and it, read from the top: each a block
    /// laid out in the shape it has, a tree to the right unless it says
    /// otherwise, whose topic is a rib of 16 forward of the bone. Where a
    /// tall block would then come within 4 of the bone at its corner, it
    /// stands further off. Rows are 10 apart and 10 from the topic, and the
    /// row nearest the spine 16 from it. A bone with no rows rises 28. The
    /// fold dot is beyond the topic's end away from the spine.
    struct BoneShape: Shape {
        var direction: Direction
        var above: Bool
        var growth: MapGrowth { above ? .up : .down }
        var sequence: MapGrowth { .down }
        var runKind: MapRun { .column }
        var lanes: Int { 1 }

        func direction(ofLane lane: Int) -> Direction { direction }

        func stacking(ofLane lane: Int, _ context: ShapeContext) -> Stacking {
            Stacking(gap: context.metrics.siblingGap, away: direction.growth)
        }

        func parent(ofChild index: Int?, inLane lane: Int) -> Parent {
            .side(direction)
        }

        func arrange(own: CGSize, lanes: [[Extent]], _ context: ShapeContext) -> Arrangement {
            // Forward from the foot, at (0, 0), down being down.
            let metrics = context.metrics
            let rows = lanes.first ?? []
            let slant = MapLayout.slant(metrics)
            let gap = metrics.siblingGap, rib = metrics.fishboneRib
            let stacked = rows.reduce(0) { $0 + $1.size.height } + gap * CGFloat(rows.count)
            let rise = rows.isEmpty ? metrics.fishboneBoneGap : stacked + rib
            let tip = CGPoint(x: slant * rise, y: above ? -rise : rise)
            let topic = CGRect(x: tip.x - own.width / 2, y: above ? tip.y - own.height : tip.y,
                               width: own.width, height: own.height)
            var rects: [CGRect] = []
            var top = above ? tip.y + gap : rib
            for row in rows {
                let bottom = top + row.size.height
                let corner = slant * max(abs(top), abs(bottom))
                let left: CGFloat
                if let frame = row.frame {
                    left = max(slant * abs(top + frame.midY) + rib, corner + rib / 4)
                } else {
                    left = corner + rib
                }
                rects.append(CGRect(x: left, y: top, width: row.size.width, height: row.size.height))
                top = bottom + gap
            }
            let foot = CGPoint.zero
            let slabs = [Slab(from: above ? tip : foot, to: above ? foot : tip), Slab(topic)] + rects.map { Slab($0) }
            // The block holds the foot as well as the topic and the rows.
            let held = rects.reduce(topic) { $0.union($1) }
            let low = CGPoint(x: min(foot.x, held.minX), y: min(foot.y, held.minY))
            let high = CGPoint(x: max(foot.x, held.maxX), y: max(foot.y, held.maxY))
            let made = Forward(bounds: CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y),
                               direction: direction)
            return Arrangement(size: made.size, frame: made.rect(topic), places: [rects.map { made.rect($0).origin }],
                               anchor: made.point(foot), bone: Bone(above: above, slabs: slabs))
        }

        /// The rib: level from the bone to the middle of the row's topic's
        /// leading edge.
        func line(from parent: CGRect, to child: CGRect, child id: String, lane: Int, _ context: ShapeContext) -> MapLine? {
            let tip = CGPoint(x: parent.midX, y: above ? parent.maxY : parent.minY)
            let back = MapLayout.slant(context.metrics) * abs(child.midY - tip.y)
            let start = CGPoint(x: direction == .left ? tip.x + back : tip.x - back, y: child.midY)
            let end = CGPoint(x: direction == .left ? child.maxX : child.minX, y: child.midY)
            return MapLine(topic: id, kind: .straight, points: [start, end], growth: direction.growth)
        }
    }

    /// Where a fishbone's bones go, forward, the spine at height 0.
    fileprivate enum Bones {
        /// Each piece's rect and where its foot is on the spine. A bone goes
        /// as near the one before it as keeps it 28 clear, at every height
        /// within 28 of each other, of everything already on its side, and
        /// never before the one before it. Anything else, a group's block
        /// that holds bones on both sides, is a wall: it stands 28 clear of
        /// all that came before, and all that comes after stands 28 clear
        /// of it.
        static func place(_ pieces: [Extent], from start: CGFloat, _ direction: Direction, _ metrics: MapMetrics)
            -> (rects: [CGRect], feet: [CGFloat]) {
            let gap = metrics.fishboneBoneGap
            var wall = start
            var farthest = -CGFloat.infinity
            var lastFoot = -CGFloat.infinity
            var sides: [[Slab]] = [[], []]
            var rects: [CGRect] = []
            var feet: [CGFloat] = []
            for piece in pieces {
                let meeting = MapLayout.forwardMeeting(piece, direction)
                let local = CGRect(x: -meeting.x, y: -meeting.y, width: piece.size.width, height: piece.size.height)
                if let bone = piece.bone {
                    let side = bone.above ? 0 : 1
                    let nearest = bone.slabs.map { min($0.topLeft, $0.bottomLeft) }.min() ?? 0
                    var foot = max(lastFoot, wall - nearest)
                    for placed in sides[side] {
                        for slab in bone.slabs { foot = max(foot, shift(clearing: placed, slab, by: gap)) }
                    }
                    for slab in bone.slabs {
                        var moved = slab
                        moved.topLeft += foot
                        moved.bottomLeft += foot
                        moved.topRight += foot
                        moved.bottomRight += foot
                        sides[side].append(moved)
                        farthest = max(farthest, moved.topRight, moved.bottomRight)
                    }
                    lastFoot = foot
                    rects.append(local.offsetBy(dx: foot, dy: 0))
                    feet.append(foot)
                } else {
                    let x = max(wall, farthest + gap)
                    rects.append(CGRect(x: x, y: local.minY, width: local.width, height: local.height))
                    feet.append(x + meeting.x)
                    wall = x + local.width + gap
                    farthest = max(farthest, x + local.width)
                    lastFoot = max(lastFoot, x + meeting.x)
                }
            }
            return (rects, feet)
        }

        /// The least foot that puts `slab`, measured from its foot, `gap`
        /// forward of `placed` at every height where both are, or where they
        /// come within `gap` of each other.
        private static func shift(clearing placed: Slab, _ slab: Slab, by gap: CGFloat) -> CGFloat {
            let low = max(placed.top - gap, slab.top), high = min(placed.bottom + gap, slab.bottom)
            guard low <= high else { return -.infinity }
            func at(_ y: CGFloat, _ slab: Slab, left: Bool) -> CGFloat {
                let span = slab.bottom - slab.top
                let t = span > 0 ? min(max((y - slab.top) / span, 0), 1) : 0
                return left ? slab.topLeft + (slab.bottomLeft - slab.topLeft) * t
                    : slab.topRight + (slab.bottomRight - slab.topRight) * t
            }
            var shift = -CGFloat.infinity
            for y in [low, high, placed.top, placed.bottom] where y >= low && y <= high {
                shift = max(shift, at(y, placed, left: false) - at(y, slab, left: true) + gap)
            }
            return shift
        }
    }

    // MARK: The outline

    /// The outline: a row for each topic that shows, in the order centre,
    /// then depth first, a summary's topic after the last topic of its run,
    /// each at its depth times the list's indent, as wide as `size` says,
    /// rows 6 apart from (0, 0). Floating topics follow, under a rule
    /// halfway between the last attached row and the first floating one.
    /// No lines, boundaries or brackets; a fold dot 13 to the left of each
    /// row with something under it, the centre's excepted as in the map.
    static func outline(_ document: MindMapDocument, root: String?, width: CGFloat, metrics: MapMetrics,
                        size: (String) -> CGSize) -> MapLayout {
        var layout = MapLayout()
        layout.isOutline = true
        layout.outlineWidth = width
        let shown = root ?? document.rootID
        guard document.topics[shown] != nil else { return layout }
        func held(_ value: CGFloat) -> CGFloat { value.isFinite ? max(0, value) : 0 }
        var roots = [shown]
        if root == nil { roots += document.floating }
        var seen = Set<String>()
        var y: CGFloat = 0
        var bounds = CGRect.null
        let radius = metrics.foldDotRadius
        for top in roots where document.topics[top] != nil && seen.insert(top).inserted {
            if top != shown, layout.rule == nil, let last = layout.order.last.flatMap({ layout.frames[$0] }) {
                layout.rule = (last.maxY + y) / 2
            }
            var stack = [(top, 0)]
            while let (id, depth) = stack.popLast() {
                let asked = size(id)
                let frame = CGRect(x: CGFloat(depth) * metrics.listIndent, y: y, width: held(asked.width),
                                   height: held(asked.height))
                y = frame.maxY + metrics.listRowGap
                layout.frames[id] = frame
                layout.order.append(id)
                layout.growth[id] = .down
                layout.sequence[id] = .down
                layout.runs[id] = .list
                bounds = bounds.union(frame)
                let under = (document.childOrder[id] ?? []).filter { document.topics[$0] != nil }
                if !under.isEmpty && id != document.rootID {
                    let dot = CGPoint(x: frame.minX - metrics.toggleDistance, y: frame.midY)
                    layout.toggles[id] = dot
                    bounds = bounds.union(CGRect(x: dot.x - radius, y: dot.y - radius, width: 2 * radius, height: 2 * radius))
                }
                guard document.topics[id]?.folded != true else { continue }
                let rows = outlineRows(under, in: document).filter { seen.insert($0).inserted }
                stack.append(contentsOf: rows.reversed().map { ($0, depth + 1) })
            }
        }
        layout.bounds = bounds.isNull ? nil : bounds
        return layout
    }

    /// A topic's children as rows: each summary's topic after the last of
    /// the topics it sums up, and one that sums up none of them at the end.
    private static func outlineRows(_ under: [String], in document: MindMapDocument) -> [String] {
        let ordinary = under.filter { document.topics[$0]?.summary == nil }
        let summaries = under.filter { document.topics[$0]?.summary != nil }
        guard !summaries.isEmpty else { return ordinary }
        var place: [String: Int] = [:]
        for (index, id) in ordinary.enumerated() where place[id] == nil { place[id] = index }
        var after: [Int: [String]] = [:]
        var loose: [String] = []
        for summary in summaries {
            if let last = (document.topics[summary]?.summary ?? []).compactMap({ place[$0] }).max() {
                after[last, default: []].append(summary)
            } else {
                loose.append(summary)
            }
        }
        var rows: [String] = []
        for (index, id) in ordinary.enumerated() {
            rows.append(id)
            rows += after[index] ?? []
        }
        return rows + loose
    }
}
