import CoreGraphics
import Foundation

// How a run of blocks is stacked, how a summary is put beside its run, and
// the shapes that stack: a tree to a side, the two sides of a map's centre,
// an org chart and a list. Each shape is a function from a topic's own size
// and its children's blocks to a block; the engine in `MapLayout.swift`
// makes the groups first and places what a shape arranges.

extension MapLayout.Stacking {
    /// A run of blocks, one after another `gap` apart: in a column aligned
    /// on the edge toward the parent, or in a row aligned on the edge toward
    /// it. Its size, and each block's top left.
    func stack(_ sizes: [CGSize]) -> (size: CGSize, places: [CGPoint]) {
        var places: [CGPoint] = []
        places.reserveCapacity(sizes.count)
        var along: CGFloat = 0
        var across: CGFloat = 0
        switch away {
        case .right, .left:
            for size in sizes {
                if !places.isEmpty { along += gap }
                places.append(CGPoint(x: 0, y: along))
                along += size.height
                across = max(across, size.width)
            }
            if away == .left {
                for index in places.indices { places[index].x = across - sizes[index].width }
            }
            return (CGSize(width: across, height: along), places)
        case .down, .up:
            for size in sizes {
                if !places.isEmpty { along += gap }
                places.append(CGPoint(x: along, y: 0))
                along += size.width
                across = max(across, size.height)
            }
            if away == .up {
                for index in places.indices { places[index].y = across - sizes[index].height }
            }
            return (CGSize(width: along, height: across), places)
        }
    }

    /// A summary's block: its run, a bracket on the side away from the
    /// parent, space, and its topic's block at the middle of the run. The
    /// run keeps the block's edge toward the parent, so that it lines up
    /// with the siblings around it. Where the run and the topic's block go,
    /// and the bracket, all from the group's top left.
    func summarize(run: CGSize, topic: CGSize, _ metrics: MapMetrics)
        -> (size: CGSize, run: CGPoint, topic: CGPoint, brace: MapBrace) {
        let beyond = metrics.bracketWidth + metrics.bracketGap
        switch away {
        case .right, .left:
            let height = max(run.height, topic.height)
            let runY = (height - run.height) / 2
            let topicY = (height - topic.height) / 2
            let size = CGSize(width: run.width + beyond + topic.width, height: height)
            if away == .right {
                let back = run.width
                return (size, CGPoint(x: 0, y: runY), CGPoint(x: back + beyond, y: topicY),
                        MapBrace(from: CGPoint(x: back, y: runY), to: CGPoint(x: back, y: runY + run.height), growth: .right))
            }
            let back = topic.width + beyond
            return (size, CGPoint(x: back, y: runY), CGPoint(x: 0, y: topicY),
                    MapBrace(from: CGPoint(x: back, y: runY), to: CGPoint(x: back, y: runY + run.height), growth: .left))
        case .down, .up:
            let width = max(run.width, topic.width)
            let runX = (width - run.width) / 2
            let topicX = (width - topic.width) / 2
            let size = CGSize(width: width, height: run.height + beyond + topic.height)
            if away == .down {
                let back = run.height
                return (size, CGPoint(x: runX, y: 0), CGPoint(x: topicX, y: back + beyond),
                        MapBrace(from: CGPoint(x: runX, y: back), to: CGPoint(x: runX + run.width, y: back), growth: .down))
            }
            let back = topic.height + beyond
            return (size, CGPoint(x: runX, y: back), CGPoint(x: topicX, y: 0),
                    MapBrace(from: CGPoint(x: runX, y: back), to: CGPoint(x: runX + run.width, y: back), growth: .up))
        }
    }
}

extension MapLayout {
    /// The line that leaves the side of a parent growing right or left and
    /// reaches the near side of the child, always a curve. It bends inside
    /// the gap, from the middle of the parent's facing edge to `turn`, at
    /// the far side of the gap level with the child, and then runs level to
    /// the child's leading edge. The gap lies outside every block, and the
    /// level run lies at the child's middle height, which only the child's
    /// own block and a boundary's padding share: so a line to a child inside
    /// a boundary, or to an org chart whose row sticks out toward the
    /// parent, crosses nothing.
    fileprivate static func sideLine(from parent: CGRect, to child: CGRect, child id: String, growth: MapGrowth,
                                     _ context: ShapeContext) -> MapLine {
        let left = growth == .left
        let gap = context.isCentre ? context.metrics.centreGap : context.metrics.childGap
        let start = CGPoint(x: left ? parent.minX : parent.maxX, y: parent.midY)
        let end = CGPoint(x: left ? child.maxX : child.minX, y: child.midY)
        let turn = CGPoint(x: left ? start.x - gap : start.x + gap, y: end.y)
        return MapLine(topic: id, kind: .curve, points: [start, turn, end], growth: growth)
    }

    /// Children in a column beside the topic, which stands at the middle of
    /// the column's height: 40 off and 10 apart, or for the centre's main
    /// topics 56 off and 18 apart. Growing left is growing right mirrored.
    struct SideTreeShape: Shape {
        var direction: Direction
        var growth: MapGrowth { direction.growth }
        var sequence: MapGrowth { .down }
        var runKind: MapRun { .column }
        var lanes: Int { 1 }

        func direction(ofLane lane: Int) -> Direction { direction }

        func stacking(ofLane lane: Int, _ context: ShapeContext) -> Stacking {
            Stacking(gap: context.isCentre ? context.metrics.mainTopicGap : context.metrics.siblingGap, away: growth)
        }

        func arrange(own: CGSize, lanes: [[Extent]], _ context: ShapeContext) -> Arrangement {
            let column = stacking(ofLane: 0, context).stack((lanes.first ?? []).map(\.size))
            guard !column.places.isEmpty else {
                return Arrangement(size: own, frame: CGRect(origin: .zero, size: own), places: [[]])
            }
            let gap = context.isCentre ? context.metrics.centreGap : context.metrics.childGap
            let height = max(own.height, column.size.height)
            let width = own.width + gap + column.size.width
            let topicY = (height - own.height) / 2
            let columnY = (height - column.size.height) / 2
            let topicX = growth == .left ? width - own.width : 0
            let columnX = growth == .left ? 0 : own.width + gap
            let places = column.places.map { CGPoint(x: $0.x + columnX, y: $0.y + columnY) }
            return Arrangement(size: CGSize(width: width, height: height),
                               frame: CGRect(origin: CGPoint(x: topicX, y: topicY), size: own), places: [places])
        }

        func line(from parent: CGRect, to child: CGRect, child id: String, lane: Int, _ context: ShapeContext) -> MapLine? {
            MapLayout.sideLine(from: parent, to: child, child: id, growth: growth, context)
        }
    }

    /// The root shown as a map: its children with the right side in a
    /// column to its right and the others in a column to its left, each
    /// side as a tree to that side, and the topic at the middle of the
    /// taller column.
    struct TwoSidedShape: Shape {
        var growth: MapGrowth { .right }
        var sequence: MapGrowth { .down }
        var runKind: MapRun { .column }
        var lanes: Int { 2 }

        func direction(ofLane lane: Int) -> Direction { lane == 0 ? .right : .left }

        func stacking(ofLane lane: Int, _ context: ShapeContext) -> Stacking {
            SideTreeShape(direction: direction(ofLane: lane)).stacking(ofLane: 0, context)
        }

        func arrange(own: CGSize, lanes: [[Extent]], _ context: ShapeContext) -> Arrangement {
            let right = stacking(ofLane: 0, context).stack((lanes.first ?? []).map(\.size))
            let left = stacking(ofLane: 1, context).stack(lanes.count > 1 ? lanes[1].map(\.size) : [])
            let gap = context.isCentre ? context.metrics.centreGap : context.metrics.childGap
            let rightGap = right.places.isEmpty ? 0 : gap
            let leftGap = left.places.isEmpty ? 0 : gap
            let height = max(own.height, right.size.height, left.size.height)
            let topicX = left.size.width + leftGap
            let rightX = topicX + own.width + rightGap
            let rightY = (height - right.size.height) / 2
            let leftY = (height - left.size.height) / 2
            return Arrangement(
                size: CGSize(width: rightX + right.size.width, height: height),
                frame: CGRect(origin: CGPoint(x: topicX, y: (height - own.height) / 2), size: own),
                places: [right.places.map { CGPoint(x: $0.x + rightX, y: $0.y + rightY) },
                         left.places.map { CGPoint(x: $0.x, y: $0.y + leftY) }])
        }

        func line(from parent: CGRect, to child: CGRect, child id: String, lane: Int, _ context: ShapeContext) -> MapLine? {
            MapLayout.sideLine(from: parent, to: child, child: id, growth: direction(ofLane: lane).growth, context)
        }
    }

    /// Children in a row 40 below the topic, 16 apart, the topic over the
    /// middle of the row. Lines go down from the topic, across halfway
    /// between the two levels, and down to each child.
    struct OrgChartShape: Shape {
        /// The way the children carry on, right or left, for a shape of
        /// their own that grows to a side.
        var direction: Direction
        var growth: MapGrowth { .down }
        var sequence: MapGrowth { .right }
        var runKind: MapRun { .row }
        var lanes: Int { 1 }

        func direction(ofLane lane: Int) -> Direction { direction }

        func stacking(ofLane lane: Int, _ context: ShapeContext) -> Stacking {
            Stacking(gap: context.metrics.orgSiblingGap, away: .down)
        }

        func arrange(own: CGSize, lanes: [[Extent]], _ context: ShapeContext) -> Arrangement {
            let row = stacking(ofLane: 0, context).stack((lanes.first ?? []).map(\.size))
            guard !row.places.isEmpty else {
                return Arrangement(size: own, frame: CGRect(origin: .zero, size: own), places: [[]])
            }
            let width = max(own.width, row.size.width)
            let rowX = (width - row.size.width) / 2
            let rowY = own.height + context.metrics.orgLevelGap
            return Arrangement(size: CGSize(width: width, height: rowY + row.size.height),
                               frame: CGRect(origin: CGPoint(x: (width - own.width) / 2, y: 0), size: own),
                               places: [row.places.map { CGPoint(x: $0.x + rowX, y: $0.y + rowY) }])
        }

        func line(from parent: CGRect, to child: CGRect, child id: String, lane: Int, _ context: ShapeContext) -> MapLine? {
            let across = parent.maxY + context.metrics.orgLevelGap / 2
            return MapLine(topic: id, kind: .elbow, points: [
                CGPoint(x: parent.midX, y: parent.maxY), CGPoint(x: parent.midX, y: across),
                CGPoint(x: child.midX, y: across), CGPoint(x: child.midX, y: child.minY),
            ], growth: .down)
        }
    }

    /// Children in a column under the topic, indented 22 from its leading
    /// edge and 6 apart. Lines go down from half the indent inside the
    /// leading edge and across to each child. Under a topic growing left
    /// the leading edge is the right one.
    ///
    /// A list that grows up, a timeline's above its line, is the same
    /// turned over top to bottom and not end to end: its rows are stacked
    /// above the topic in their order, the last nearest it, its lines go up
    /// from the topic's top edge, and its rows' lists grow up too. On a
    /// timeline's line the topic's fold dot is above or below it, the way
    /// the list grows, since it cannot sit on the line, and the list stands
    /// 14 beyond the fold dot, not 6 from the topic: 34 from the topic.
    struct ListShape: Shape {
        var direction: Direction
        /// `.up` for a list that grows up, `.down` for one hung below a
        /// timeline's line, whose fold dot is below its topic, and `nil`
        /// for every other list, whose dot is beside its topic.
        var vertical: MapGrowth?
        /// On a timeline's line.
        var onLine = false

        init(direction: Direction, vertical: MapGrowth? = nil, onLine: Bool = false) {
            self.direction = direction
            self.vertical = vertical
            self.onLine = onLine
        }

        var rises: Bool { vertical == .up }
        var growth: MapGrowth { vertical ?? direction.growth }
        var sequence: MapGrowth { .down }
        var runKind: MapRun { .list }
        var lanes: Int { 1 }

        func direction(ofLane lane: Int) -> Direction { direction }

        func parent(ofChild index: Int?, inLane lane: Int) -> Parent {
            rises ? .rising(direction) : .side(direction)
        }

        func stacking(ofLane lane: Int, _ context: ShapeContext) -> Stacking {
            Stacking(gap: context.metrics.listRowGap, away: direction.growth)
        }

        func arrange(own: CGSize, lanes: [[Extent]], _ context: ShapeContext) -> Arrangement {
            let column = stacking(ofLane: 0, context).stack((lanes.first ?? []).map(\.size))
            guard !column.places.isEmpty else {
                return Arrangement(size: own, frame: CGRect(origin: .zero, size: own), places: [[]])
            }
            let indent = context.metrics.listIndent
            // On a timeline's line, `own` holds the fold dot's room when the
            // topic has one, so the list stands 14 beyond the fold dot.
            let gap = onLine ? context.metrics.timelineListGap : context.metrics.listRowGap
            let width = max(own.width, indent + column.size.width)
            let topicY = rises ? column.size.height + gap : 0
            let columnY = rises ? 0 : own.height + gap
            let topicX = direction == .left ? width - own.width : 0
            let columnX = direction == .left ? width - indent - column.size.width : indent
            return Arrangement(size: CGSize(width: width, height: own.height + gap + column.size.height),
                               frame: CGRect(origin: CGPoint(x: topicX, y: topicY), size: own),
                               places: [column.places.map { CGPoint(x: $0.x + columnX, y: $0.y + columnY) }])
        }

        func line(from parent: CGRect, to child: CGRect, child id: String, lane: Int, _ context: ShapeContext) -> MapLine? {
            // Half the indent in, or the middle of a topic narrower than
            // the indent, so that the line always leaves the topic itself.
            let inset = min(context.metrics.listIndent / 2, parent.width / 2)
            let x = direction == .left ? parent.maxX - inset : parent.minX + inset
            let end = direction == .left ? child.maxX : child.minX
            let edge = rises ? parent.minY : parent.maxY
            return MapLine(topic: id, kind: .elbow, points: [
                CGPoint(x: x, y: edge), CGPoint(x: x, y: child.midY), CGPoint(x: end, y: child.midY),
            ], growth: rises ? .up : .down)
        }
    }
}
