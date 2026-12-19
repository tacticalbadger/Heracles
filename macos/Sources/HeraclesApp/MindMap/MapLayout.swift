import CoreGraphics
import Foundation

/// The way something grows from a topic: its children, a line, a bracket's
/// point.
enum MapGrowth: Sendable {
    case right, left, down, up
}

/// Every measure the layout uses, in points, as the design gives them. The
/// engine reads no number from anywhere else. Type sizes and a topic's
/// padding are the topic's own measure, made where a topic is measured.
struct MapMetrics: Equatable, Sendable {
    // Tree to a side, and a map's two sides.
    var siblingGap: CGFloat = 10
    var mainTopicGap: CGFloat = 18
    var childGap: CGFloat = 40
    var centreGap: CGFloat = 56
    // Org chart.
    var orgSiblingGap: CGFloat = 16
    var orgLevelGap: CGFloat = 40
    // List.
    var listIndent: CGFloat = 22
    var listRowGap: CGFloat = 6
    // Timeline.
    var timelineColumnGap: CGFloat = 32
    var timelineListGap: CGFloat = 14
    // Fishbone.
    var fishboneAngle: CGFloat = 60
    var fishboneBoneGap: CGFloat = 28
    var fishboneRib: CGFloat = 16
    // Boundary.
    var boundaryPadding: CGFloat = 10
    var boundaryTitleSpace: CGFloat = 18
    // Summary.
    var bracketWidth: CGFloat = 14
    var bracketGap: CGFloat = 10
    // The fold dot, and how far beyond its topic its middle lies.
    var foldDotRadius: CGFloat = 7
    var toggleDistance: CGFloat = 13
    var plusRadius: CGFloat = 8

    static let standard = MapMetrics()
}

/// A line from a topic to a child, or a line a shape draws of its own.
struct MapLine: Equatable, Sendable {
    enum Kind: Sendable {
        case curve, elbow, straight
    }

    /// The topic it reaches. `nil` for a timeline's line and a fishbone's
    /// spine.
    var topic: String?
    var kind: Kind
    /// In the layout's coordinates: a curve's two ends (the drawer bends
    /// it), an elbow's corners in order from the parent, a straight line's
    /// two ends.
    var points: [CGPoint]
    /// Which way it leaves its parent.
    var growth: MapGrowth
}

/// A summary's bracket. `from` and `to` are its two ends along the run, on
/// its back, the side toward the run: for a column the top and the bottom
/// of the run's block, for a row its left and its right. Its point lies
/// `bracketWidth` further the way of `growth`, which is the way its topic
/// lies.
struct MapBrace: Equatable, Sendable {
    var from: CGPoint
    var to: CGPoint
    var growth: MapGrowth
}

/// Where every topic that shows goes, and what is drawn between them.
///
/// How it works. Each topic that shows is made a *block*: a size, the
/// topic's own frame inside it, and its children's blocks placed inside it.
/// A first pass walks down from the root with a stack of its own, asks each
/// topic's size once, and works out the shape in effect at each topic (its
/// own, or the one it inherits, carried down rather than asked for) and the
/// way it grows; it sorts each topic's children into lanes (the two sides
/// of a map's centre, or one) and finds the boundaries and summaries among
/// them. A second pass goes back up, children before parents, and builds
/// each topic's block from its children's blocks: in each lane the runs a
/// boundary or a summary holds are first made one block each, innermost
/// first (`MapLayout+Stack.swift`), and then the topic's shape arranges its
/// own frame and the lanes' blocks. A third pass gives the blocks their
/// places from the root down, again with a stack, and as it reaches each
/// topic it has its frame, the line from its parent, its toggle, and the
/// frames and brackets of the groups it passes through. Because a block
/// holds everything under its topic and blocks never overlap, no two topics
/// do, in any shape or mixture of shapes. Every pass is linear in the
/// topics that show, and none recurses.
struct MapLayout: Equatable, Sendable {
    /// Every topic that shows.
    var frames: [String: CGRect] = [:]
    /// Those topics, in reading order.
    var order: [String] = []
    /// Which way each one's children grow, or would.
    var growth: [String: MapGrowth] = [:]
    var lines: [MapLine] = []
    var boundaries: [String: CGRect] = [:]
    /// By the summary's topic.
    var braces: [String: MapBrace] = [:]
    /// The middle of the fold dot of each showing topic that has children.
    var toggles: [String: CGPoint] = [:]
    /// The outline's rule above floating topics.
    var rule: CGFloat?
    /// `nil` with nothing showing.
    var bounds: CGRect?

    /// `root` is the topic shown as the whole map: the centre when `nil`.
    /// Floating topics show only then. `outlineWidth` given, the map is laid
    /// out as the outline (Task 9). `size` is asked once for each topic that
    /// shows.
    static func make(_ document: MindMapDocument, root: String? = nil, outlineWidth: CGFloat? = nil,
                     metrics: MapMetrics = .standard, size: (String) -> CGSize) -> MapLayout {
        let shown = root ?? document.rootID
        guard document.topics[shown] != nil else { return MapLayout() }
        var engine = Engine(document: document, metrics: metrics)
        var roots = [engine.addRoot(shown, structure: document.structure(of: shown), twoSided: true, size: size)]
        if root == nil {
            for id in document.floating where document.topics[id] != nil {
                guard let root = engine.addFloating(id, size: size) else { continue }
                roots.append(root)
            }
        }
        engine.grow(size: size)
        engine.build()

        var layout = MapLayout()
        for (at, root) in roots.enumerated() {
            let frame = engine.ownFrame(of: root)
            let origin: CGPoint
            if at == 0 {
                origin = CGPoint(x: -frame.midX, y: -frame.midY)
            } else {
                let position = document.topics[engine.nodes[root].id]?.position ?? .zero
                origin = CGPoint(x: position.x - frame.minX, y: position.y - frame.minY)
            }
            engine.place(root, at: origin, into: &layout)
        }
        layout.bounds = engine.bounds(of: layout)
        return layout
    }

    // MARK: Shapes

    /// What a shape is told besides sizes.
    struct ShapeContext {
        var metrics: MapMetrics
        /// The topic is the map's centre, whose main topics stand further
        /// apart and further off.
        var isCentre: Bool
    }

    /// How a run of blocks is stacked: in a column, aligned on the edge
    /// toward the parent, when `away` is right or left; in a row, aligned on
    /// its top or its bottom, when it is down or up.
    struct Stacking {
        var gap: CGFloat
        /// The way away from the parent: where a summary's bracket goes.
        var away: MapGrowth
    }

    /// A block as a shape arranges it: its size, the topic's own frame in
    /// it, and the top left of each child block, lane by lane.
    struct Arrangement {
        var size: CGSize
        var frame: CGRect
        var places: [[CGPoint]]
    }

    /// One way of laying a topic's children out. A shape is a function from
    /// the topic's own size and its children's blocks to a block, with what
    /// the engine needs around it: how its lanes stack, so that groups in
    /// them are stacked the same way, and the line to each child. A new
    /// shape is a new type returned by `shape(for:direction:twoSided:)`;
    /// nothing else changes.
    protocol Shape {
        /// Which way the topic's children grow.
        var growth: MapGrowth { get }
        /// How many lanes the children are sorted into: two for a map's
        /// centre, the right side then the left, and one for the rest.
        var lanes: Int { get }
        /// The way the children in a lane carry on growing, right or left.
        func direction(ofLane lane: Int) -> MapGrowth
        /// How a lane, or a group in it, is stacked.
        func stacking(ofLane lane: Int, _ context: ShapeContext) -> Stacking
        /// The topic's own frame and its children's blocks, lane by lane,
        /// arranged into one block.
        func arrange(own: CGSize, lanes: [[CGSize]], _ context: ShapeContext) -> Arrangement
        /// The line from the topic to a child in a lane.
        func line(from parent: CGRect, to child: CGRect, child id: String, lane: Int, _ context: ShapeContext) -> MapLine
    }

    /// The shape a topic lays its children out in, from the shape in effect
    /// at it, the way its parent's lane grows, and whether it is the root
    /// shown, which alone can have two sides.
    static func shape(for structure: MapStructure, direction: MapGrowth, twoSided: Bool) -> any Shape {
        switch structure {
        case .map: twoSided ? TwoSidedShape() : SideTreeShape(growth: direction)
        // Laid out as a tree to the right until they have shapes of their own.
        case .right, .timeline, .fishbone: SideTreeShape(growth: .right)
        case .left: SideTreeShape(growth: .left)
        case .org: OrgChartShape(direction: direction)
        case .tree: ListShape(direction: direction)
        }
    }
}

// MARK: - The engine

extension MapLayout {
    /// A run of a lane that a boundary or a summary holds, by where its
    /// first and last topics lie in the lane.
    struct Group {
        enum Kind {
            case boundary(id: String, titled: Bool)
            /// The node of the summary's topic.
            case summary(node: Int)
        }

        var low: Int
        var high: Int
        var kind: Kind
        /// The order it was met in, which settles which of two that cut
        /// across each other is widened.
        var met: Int
    }

    /// A topic's children in one lane: their nodes in order, and the groups
    /// among them, outer before inner.
    struct Lane {
        var members: [Int] = []
        var groups: [Group] = []
    }

    /// A block: a topic's, or a group's.
    struct Block {
        var size: CGSize
        /// The topic's node, for a topic's block.
        var node: Int?
        /// The topic's own frame, for a topic's block.
        var frame: CGRect = .zero
        var parts: [Part] = []
        var mark: Mark?
    }

    /// A block inside another, at its top left.
    struct Part {
        var block: Int
        var offset: CGPoint
        var lane: Int
        /// Whether a line joins it to the topic it is under: not for a
        /// summary's topic, which has its bracket.
        var joined: Bool
    }

    /// What a group's block draws.
    enum Mark {
        /// Its frame is the whole block.
        case boundary(id: String)
        case brace(topic: String, MapBrace)
    }

    fileprivate struct Node {
        let id: String
        let size: CGSize
        let shape: any Shape
        /// The shape in effect here, which its children inherit.
        let structure: MapStructure
        let isCentre: Bool
        var hasUnder = false
        var lanes: [Lane] = []
        var block = 0
    }

    fileprivate struct Engine {
        let document: MindMapDocument
        let metrics: MapMetrics
        var nodes: [Node] = []
        var blocks: [Block] = []
        /// Topics given a node, so that a map that is not whole cannot show
        /// one twice or loop.
        var shown = Set<String>()
        /// Each node's frame, once it is placed.
        var placed: [CGRect] = []
        /// Each boundary, by index, under the parent of its first topic.
        let boundariesByParent: [String: [Int]]
        /// Boundaries laid out already, so that one across both sides of a
        /// map is laid out once.
        var laidBoundaries = Set<String>()

        init(document: MindMapDocument, metrics: MapMetrics) {
            self.document = document
            self.metrics = metrics
            var byParent: [String: [Int]] = [:]
            for (index, boundary) in document.boundaries.enumerated() {
                let first = boundary.topics.lazy.compactMap { document.topics[$0] }.first {
                    $0.parent != nil && $0.summary == nil
                }
                if let parent = first?.parent { byParent[parent, default: []].append(index) }
            }
            boundariesByParent = byParent
        }

        func context(_ node: Int) -> ShapeContext {
            ShapeContext(metrics: metrics, isCentre: nodes[node].isCentre)
        }

        func ownFrame(of node: Int) -> CGRect {
            blocks[nodes[node].block].frame
        }

        // MARK: Down: nodes

        mutating func addRoot(_ id: String, structure: MapStructure, twoSided: Bool, size: (String) -> CGSize) -> Int {
            shown.insert(id)
            return addNode(id, structure: structure, direction: .right, twoSided: twoSided, size: size)
        }

        /// A floating topic's node, or `nil` for one shown already.
        mutating func addFloating(_ id: String, size: (String) -> CGSize) -> Int? {
            guard shown.insert(id).inserted else { return nil }
            let structure = document.topics[id]?.structure ?? .right
            return addNode(id, structure: structure, direction: .right, twoSided: false, size: size)
        }

        private mutating func addNode(_ id: String, structure: MapStructure, direction: MapGrowth, twoSided: Bool,
                                      size: (String) -> CGSize) -> Int {
            let asked = size(id)
            // A size that is no size is taken as none, so that nothing it
            // touches stops being a number.
            func held(_ value: CGFloat) -> CGFloat { value.isFinite ? max(0, value) : 0 }
            let shape = MapLayout.shape(for: structure, direction: direction, twoSided: twoSided)
            nodes.append(Node(id: id, size: CGSize(width: held(asked.width), height: held(asked.height)), shape: shape,
                              structure: structure, isCentre: id == document.rootID))
            return nodes.count - 1
        }

        /// Give every topic that shows a node, from the roots down, and sort
        /// each one's children into lanes and groups.
        mutating func grow(size: (String) -> CGSize) {
            var mainSides: [String: MapSide]?
            var stack = Array(nodes.indices)
            while let at = stack.popLast() {
                let id = nodes[at].id
                guard let topic = document.topics[id] else { continue }
                let under = (document.childOrder[id] ?? []).filter { document.topics[$0] != nil }
                nodes[at].hasUnder = !under.isEmpty
                guard !topic.folded, !under.isEmpty else { continue }

                var ordinary: [String] = []
                var summaries: [String] = []
                for child in under where shown.insert(child).inserted {
                    if document.topics[child]?.summary == nil { ordinary.append(child) } else { summaries.append(child) }
                }

                let shape = nodes[at].shape
                var lanes = [[String]](repeating: [], count: shape.lanes)
                var sides: [String: MapSide] = [:]
                if shape.lanes == 2 {
                    // The centre's sides are worked out once, by the rule
                    // the map keeps; another root shown with two sides is
                    // given sides by the same rule.
                    if id == document.rootID {
                        if mainSides == nil { mainSides = document.mainSides }
                        sides = mainSides ?? [:]
                    }
                    var right = 0, left = 0
                    for child in ordinary {
                        let side = sides[child] ?? document.topics[child]?.side ?? (right <= left ? .right : .left)
                        if side == .right { right += 1 } else { left += 1 }
                        lanes[side == .right ? 0 : 1].append(child)
                    }
                } else {
                    lanes[0] = ordinary
                }
                var place: [String: (lane: Int, at: Int)] = [:]
                for (lane, members) in lanes.enumerated() {
                    for (index, child) in members.enumerated() { place[child] = (lane, index) }
                }

                // Each group's span in the lane of its first topic there. A
                // name that is not a child here, or is in another lane, is
                // let go, and a group with none left is passed over.
                func span(_ names: [String]) -> (lane: Int, low: Int, high: Int)? {
                    guard let lane = names.lazy.compactMap({ place[$0]?.lane }).first else { return nil }
                    let ats = names.compactMap { name in place[name].flatMap { $0.lane == lane ? $0.at : nil } }
                    guard let low = ats.min(), let high = ats.max() else { return nil }
                    return (lane, low, high)
                }
                var groups = [[(low: Int, high: Int, kind: GroupSource)]](repeating: [], count: shape.lanes)
                for index in boundariesByParent[id] ?? [] {
                    let boundary = document.boundaries[index]
                    guard let found = span(boundary.topics), laidBoundaries.insert(boundary.id).inserted else { continue }
                    groups[found.lane].append((found.low, found.high, .boundary(boundary.id, !boundary.title.isEmpty)))
                }
                for summary in summaries {
                    if let found = span(document.topics[summary]?.summary ?? []) {
                        groups[found.lane].append((found.low, found.high, .summary(summary)))
                    } else {
                        // A summary of nothing that shows here stands as an
                        // ordinary topic at the end, as the map makes one
                        // with none left.
                        lanes[sides[summary] == .left && shape.lanes == 2 ? 1 : 0].append(summary)
                    }
                }

                let structure = nodes[at].structure
                var made: [Lane] = []
                for (lane, members) in lanes.enumerated() {
                    let direction = shape.direction(ofLane: lane)
                    func child(_ id: String) -> Int {
                        let own = document.topics[id]?.structure ?? structure
                        let node = addNode(id, structure: own, direction: direction, twoSided: false, size: size)
                        stack.append(node)
                        return node
                    }
                    var result = Lane()
                    result.members = members.map(child)
                    var kept: [Group] = []
                    for (met, raw) in groups[lane].enumerated() {
                        let kind: Group.Kind
                        switch raw.kind {
                        case let .boundary(id, titled): kind = .boundary(id: id, titled: titled)
                        case let .summary(id): kind = .summary(node: child(id))
                        }
                        kept.append(Group(low: raw.low, high: raw.high, kind: kind, met: met))
                    }
                    result.groups = Self.nested(kept)
                    made.append(result)
                }
                nodes[at].lanes = made
            }
        }

        /// What a group is before its summary's topic has a node.
        enum GroupSource {
            case boundary(String, Bool)
            case summary(String)
        }

        /// Groups that do not cut across each other, outer before inner.
        /// Of two that cut across, the one met later is widened to hold the
        /// other, for the layout only. Of two over the same run, a summary
        /// holds a boundary, so that its bracket stands outside the frame,
        /// and otherwise the one met first holds the other.
        static func nested(_ groups: [Group]) -> [Group] {
            var groups = groups
            for later in groups.indices {
                var widened = true
                while widened {
                    widened = false
                    for earlier in 0..<later {
                        let one = groups[earlier], other = groups[later]
                        let meet = one.low <= other.high && one.high >= other.low
                        let inside = one.low >= other.low && one.high <= other.high
                        let around = one.low <= other.low && one.high >= other.high
                        guard meet, !inside, !around else { continue }
                        groups[later].low = min(one.low, other.low)
                        groups[later].high = max(one.high, other.high)
                        widened = true
                    }
                }
            }
            func rank(_ group: Group) -> Int {
                if case .summary = group.kind { return 0 }
                return 1
            }
            return groups.sorted { one, other in
                if one.low != other.low { return one.low < other.low }
                if one.high != other.high { return one.high > other.high }
                if rank(one) != rank(other) { return rank(one) < rank(other) }
                return one.met < other.met
            }
        }

        // MARK: Up: blocks

        /// Build every node's block, children before parents. A child's node
        /// always comes after its parent's, so going backwards is enough.
        mutating func build() {
            for at in nodes.indices.reversed() {
                let node = nodes[at]
                guard !node.lanes.isEmpty else {
                    blocks.append(Block(size: node.size, node: at, frame: CGRect(origin: .zero, size: node.size)))
                    nodes[at].block = blocks.count - 1
                    continue
                }
                let context = context(at)
                var lanes: [[Piece]] = []
                for (index, lane) in node.lanes.enumerated() {
                    lanes.append(stackGroups(lane, stacking: node.shape.stacking(ofLane: index, context), lane: index))
                }
                let arrangement = node.shape.arrange(own: node.size, lanes: lanes.map { $0.map { blocks[$0.block].size } },
                                                     context)
                var parts: [Part] = []
                for (index, pieces) in lanes.enumerated() {
                    for (piece, offset) in zip(pieces, arrangement.places[index]) {
                        parts.append(Part(block: piece.block, offset: offset, lane: index, joined: piece.joined))
                    }
                }
                blocks.append(Block(size: arrangement.size, node: at, frame: arrangement.frame, parts: parts))
                nodes[at].block = blocks.count - 1
            }
        }

        /// A lane's pieces, each group's run made one block. The lane is read
        /// once with a stack of the groups open at each topic: a group opens
        /// at its first topic and, at its last, is closed into a block that
        /// takes its place in the group around it.
        private mutating func stackGroups(_ lane: Lane, stacking: Stacking, lane index: Int) -> [Piece] {
            var open: [(group: Int?, pieces: [Piece])] = [(nil, [])]
            var next = 0
            for (at, member) in lane.members.enumerated() {
                while next < lane.groups.count, lane.groups[next].low == at {
                    open.append((next, []))
                    next += 1
                }
                open[open.count - 1].pieces.append(Piece(block: nodes[member].block, joined: true))
                while let top = open.last, let group = top.group, lane.groups[group].high <= at {
                    open.removeLast()
                    let block = groupBlock(lane.groups[group], pieces: top.pieces, stacking: stacking, lane: index)
                    open[open.count - 1].pieces.append(Piece(block: block, joined: true))
                }
            }
            return open[0].pieces
        }

        /// A block in a lane, and whether a line joins it to the topic.
        struct Piece {
            var block: Int
            var joined: Bool
        }

        /// A group's block, added to the blocks. Its run is stacked as the
        /// lane stacks; a boundary pads it, and a summary puts its bracket
        /// and its topic's block beyond it.
        private mutating func groupBlock(_ group: Group, pieces: [Piece], stacking: Stacking, lane: Int) -> Int {
            let run = stacking.stack(pieces.map { blocks[$0.block].size })
            var parts = zip(pieces, run.places).map { piece, offset in
                Part(block: piece.block, offset: offset, lane: lane, joined: piece.joined)
            }
            let block: Block
            switch group.kind {
            case let .boundary(id, titled):
                let room = metrics.boundaryPadding
                let top = room + (titled ? metrics.boundaryTitleSpace : 0)
                for index in parts.indices {
                    parts[index].offset.x += room
                    parts[index].offset.y += top
                }
                let size = CGSize(width: run.size.width + 2 * room, height: run.size.height + top + room)
                block = Block(size: size, parts: parts, mark: .boundary(id: id))
            case let .summary(node):
                let topic = nodes[node].block
                let summary = stacking.summarize(run: run.size, topic: blocks[topic].size, metrics)
                for index in parts.indices {
                    parts[index].offset.x += summary.run.x
                    parts[index].offset.y += summary.run.y
                }
                parts.append(Part(block: topic, offset: summary.topic, lane: lane, joined: false))
                block = Block(size: summary.size, parts: parts, mark: .brace(topic: nodes[node].id, summary.brace))
            }
            blocks.append(block)
            return blocks.count - 1
        }

        // MARK: Down again: places

        /// Give a root's block and everything in it their places, in reading
        /// order: a topic, then the blocks inside its block in the order its
        /// shape put them.
        mutating func place(_ root: Int, at origin: CGPoint, into layout: inout MapLayout) {
            if placed.count < nodes.count { placed = [CGRect](repeating: .null, count: nodes.count) }
            var stack: [(block: Int, origin: CGPoint, owner: Int?, lane: Int, joined: Bool)] = [
                (nodes[root].block, origin, nil, 0, false)
            ]
            while let (index, origin, owner, lane, joined) = stack.popLast() {
                let block = blocks[index]
                var inside = owner
                if let at = block.node {
                    let node = nodes[at]
                    let frame = block.frame.offsetBy(dx: origin.x, dy: origin.y)
                    placed[at] = frame
                    layout.frames[node.id] = frame
                    layout.order.append(node.id)
                    layout.growth[node.id] = node.shape.growth
                    if node.hasUnder { layout.toggles[node.id] = toggle(of: frame, growth: node.shape.growth) }
                    if let owner, joined {
                        layout.lines.append(nodes[owner].shape.line(from: placed[owner], to: frame, child: node.id,
                                                                    lane: lane, context(owner)))
                    }
                    inside = at
                } else if let mark = block.mark {
                    switch mark {
                    case let .boundary(id):
                        layout.boundaries[id] = CGRect(origin: origin, size: block.size)
                    case let .brace(topic, brace):
                        layout.braces[topic] = MapBrace(
                            from: CGPoint(x: brace.from.x + origin.x, y: brace.from.y + origin.y),
                            to: CGPoint(x: brace.to.x + origin.x, y: brace.to.y + origin.y), growth: brace.growth)
                    }
                }
                for part in block.parts.reversed() {
                    let at = CGPoint(x: origin.x + part.offset.x, y: origin.y + part.offset.y)
                    stack.append((part.block, at, inside, part.lane, part.joined))
                }
            }
        }

        /// Beyond the middle of the edge the children grow from.
        private func toggle(of frame: CGRect, growth: MapGrowth) -> CGPoint {
            let distance = metrics.toggleDistance
            switch growth {
            case .right: return CGPoint(x: frame.maxX + distance, y: frame.midY)
            case .left: return CGPoint(x: frame.minX - distance, y: frame.midY)
            case .down: return CGPoint(x: frame.midX, y: frame.maxY + distance)
            case .up: return CGPoint(x: frame.midX, y: frame.minY - distance)
            }
        }

        /// Everything laid out: frames, boundaries, brackets and fold dots.
        func bounds(of layout: MapLayout) -> CGRect? {
            var bounds = CGRect.null
            for frame in layout.frames.values { bounds = bounds.union(frame) }
            for frame in layout.boundaries.values { bounds = bounds.union(frame) }
            for brace in layout.braces.values {
                var rect = CGRect(x: min(brace.from.x, brace.to.x), y: min(brace.from.y, brace.to.y),
                                  width: abs(brace.to.x - brace.from.x), height: abs(brace.to.y - brace.from.y))
                let width = metrics.bracketWidth
                switch brace.growth {
                case .right: rect.size.width += width
                case .left: rect.origin.x -= width; rect.size.width += width
                case .down: rect.size.height += width
                case .up: rect.origin.y -= width; rect.size.height += width
                }
                bounds = bounds.union(rect)
            }
            let radius = metrics.foldDotRadius
            for point in layout.toggles.values {
                bounds = bounds.union(CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius))
            }
            return bounds.isNull ? nil : bounds
        }
    }
}
