import CoreGraphics
import Foundation

/// The way something grows from a topic: its children, a line, a bracket's
/// point.
enum MapGrowth: Sendable {
    case right, left, down, up
}

/// How a topic's children are laid one after another, for whoever must find
/// the gaps between them: down a column beside it, down a list under it,
/// along an org chart's row, along a timeline's line, or by their bones' feet
/// along a fishbone's spine.
enum MapRun: Sendable {
    case column, list, row, timeline, bones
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
    /// From a timeline's child's fold dot to its list: 14 beyond the fold
    /// dot, which lies between the child and its list.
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
    // The fold dot, and how far beyond the edge its children grow from its
    // middle lies. A block makes room for the dot where it would otherwise
    // stick out of the block or meet something in it.
    var foldDotRadius: CGFloat = 7
    /// Half the widest a folded topic's count is drawn: "99+" in 9-point
    /// semibold with 3 either side, which a relationship's words keep off.
    var foldCountHalfWidth: CGFloat = 12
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
    /// The topic it leaves: the parent of the topic it reaches, or the
    /// topic whose shape draws it. Set by the engine as it places the
    /// line, so a shape need not know it; `nil` only for a line with no
    /// parent.
    var from: String? = nil
    var kind: Kind
    /// In the layout's coordinates. A curve has three: `start`, the middle
    /// of the parent's facing edge; `turn`, at the far side of the gap
    /// between the parent and its children's column, level with the child;
    /// and `end`, the middle of the child's leading edge. It is a cubic from
    /// `start` to `turn`, its two controls at the gap's middle level with
    /// each, so that it leaves and arrives flat and bends wholly inside the
    /// gap, and then a level run from `turn` to `end`, which is nothing
    /// when the child stands at the column's edge. An elbow's points are its
    /// corners in order from the parent; a straight line's, its two ends.
    var points: [CGPoint]
    /// Which way it leaves its parent.
    var growth: MapGrowth

    /// The line as a run of points: a curve's cubic sampled in `steps` and
    /// then its level run, an elbow's and a straight line's corners as they
    /// are. The drawer strokes a real cubic from the same points; this is
    /// for hit-testing and tests.
    func path(steps: Int = 24) -> [CGPoint] {
        guard kind == .curve, let start = points.first, points.count >= 2 else { return points }
        let turn = points[1]
        let middle = (start.x + turn.x) / 2
        let one = CGPoint(x: middle, y: start.y), two = CGPoint(x: middle, y: turn.y)
        let count = max(1, steps)
        var path: [CGPoint] = []
        path.reserveCapacity(count + 2)
        for step in 0...count {
            let t = CGFloat(step) / CGFloat(count), u = 1 - t
            let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
            path.append(CGPoint(x: a * start.x + b * one.x + c * two.x + d * turn.x,
                                y: a * start.y + b * one.y + c * two.y + d * turn.y))
        }
        if let end = points.dropFirst(2).first, end != turn { path.append(end) }
        return path
    }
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
/// do, in any shape or mixture of shapes. The one exception is a fishbone,
/// whose slanting bones' blocks do overlap: it keeps the bones clear of one
/// another by their parts instead (`MapLayout+Lines.swift`). A topic's fold dot is kept inside
/// its own block, clear of its children: where a shape leaves it outside or
/// on a child, the shape is asked again with the topic and its dot as one
/// box. A tree to a side never grows back toward its parent, so that the
/// line to it never crosses its own children. Every pass is linear in the
/// topics that show, and none recurses.
/// Where a relationship's words are: how far along its curve, and the box
/// round them.
struct MapWords: Equatable, Sendable {
    var place: CGFloat
    var box: CGRect
}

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
    /// The way each showing topic's children follow one another: down a
    /// column, right along an org chart's row, right or left along a
    /// timeline's line or a fishbone's spine.
    var sequence: [String: MapGrowth] = [:]
    /// How each showing topic's children are laid one after another.
    var runs: [String: MapRun] = [:]
    /// The boundaries with a title, whose frames have a strip at the top
    /// for it.
    var titledBoundaries: Set<String> = []
    /// The outline's rule above floating topics.
    var rule: CGFloat?
    /// The layout is the outline, which draws no relationships or
    /// boundaries.
    var isOutline = false
    /// The width of the pane, for a layout that is the outline.
    var outlineWidth: CGFloat?
    /// `nil` with nothing showing.
    var bounds: CGRect?
    /// The way each relationship both of whose ends show is drawn, hit and
    /// given its words: the one that crosses the fewest other topics. None
    /// in the outline.
    var curves: [String: MapCurve] = [:]
    /// Where each relationship with words has them: the place along its
    /// curve and the box they are drawn and clicked in. Worked out with the
    /// curves, for a layout made with the words' sizes.
    var words: [String: MapWords] = [:]
    /// More relationships show than are each given a way of their own:
    /// every one takes the plain curve, with its words at its middle.
    var relationsArePlain = false

    /// The most relationships showing that are each given the way that
    /// crosses the fewest topics. Finding it tries every relationship
    /// against every topic for each of eight ways, at every layout: with a
    /// few on a map that is nothing, and with the twenty thousand a file
    /// may bring it would be seconds for every letter typed.
    static let mostRelationsRouted = 200

    /// A relationship's curve as this layout has it, or the plain curve for
    /// one it did not work out. `nil` when an end does not show.
    func curve(of relation: MapRelation) -> MapCurve? {
        if let kept = curves[relation.id] { return kept }
        guard let from = frames[relation.from], let to = frames[relation.to] else { return nil }
        return MapCurve.relation(from: from, to: to)
    }

    /// `root` is the topic shown as the whole map: the centre when `nil`.
    /// Floating topics show only then. `outlineWidth` given, the map is laid
    /// out as the outline, the width of its pane, whatever shapes it has
    /// (`MapLayout+Lines.swift`). `size` is asked once for each topic that
    /// shows.
    static func make(_ document: MindMapDocument, root: String? = nil, outlineWidth: CGFloat? = nil,
                     metrics: MapMetrics = .standard, words: (MapRelation) -> CGSize? = { _ in nil },
                     size: (String) -> CGSize) -> MapLayout {
        if let outlineWidth {
            return outline(document, root: root, width: outlineWidth, metrics: metrics, size: size)
        }
        let shown = root ?? document.rootID
        guard document.topics[shown] != nil else { return MapLayout() }
        var engine = Engine(document: document, metrics: metrics)
        var roots = [engine.addRoot(shown, structure: document.structure(of: shown), size: size)]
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
        layout.routeRelations(of: document, words: words)
        return layout
    }

    /// Work out the way each relationship takes and where its words go,
    /// and give the canvas room for a way that goes round the map. One list
    /// of every topic's frame serves them all. With more showing than
    /// `mostRelationsRouted`, each takes the plain curve and its words go
    /// at its middle, so that a file made to be slow is not.
    private mutating func routeRelations(of document: MindMapDocument, words: (MapRelation) -> CGSize?) {
        guard !document.relations.isEmpty else { return }
        let showing = document.relations.filter { frames[$0.from] != nil && frames[$0.to] != nil }
        relationsArePlain = showing.count > Self.mostRelationsRouted
        let all = relationsArePlain ? [] : Array(frames.values)
        for relation in showing {
            guard let from = frames[relation.from], let to = frames[relation.to] else { continue }
            let (curve, isPlain) = relationsArePlain
                ? (MapCurve.relation(from: from, to: to), true) : MapCurve.route(from: from, to: to, among: all)
            curves[relation.id] = curve
            if !isPlain { bounds = bounds?.union(curve.hull) }
            if let size = words(relation) {
                let place = wordsFraction(on: curve, size: size)
                self.words[relation.id] = MapWords(place: place, box: curve.wordsBox(at: place, size: size))
            }
        }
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

    /// The way a shape's children carry on growing to a side. Only right or
    /// left: a shape is never handed down or up.
    enum Direction: Sendable {
        case right, left

        var growth: MapGrowth { self == .right ? .right : .left }
    }

    /// What a topic hangs from, which settles what its own shape means.
    enum Parent {
        /// The topic is the root shown: the only one that can have two sides.
        case shownRoot
        case floating
        /// A parent whose children grow to a side, this way: a tree to a
        /// side, a side of a map, a list.
        case side(Direction)
        /// A parent whose children grow down or up, carrying this direction
        /// on for shapes that grow to a side.
        case row(Direction)
        /// A timeline, whose child stands on its line with its own topics
        /// above it or below it.
        case slot(above: Bool, Direction)
        /// A fishbone, whose child is at the end of a bone above or below
        /// its spine.
        case bone(above: Bool, Direction)
        /// A list that grows up, a timeline's above its line, whose rows'
        /// lists grow up too.
        case rising(Direction)

        /// The way shapes that grow to a side go under it: right at a root.
        var direction: Direction {
            switch self {
            case .shownRoot, .floating: .right
            case let .side(direction), let .row(direction), let .slot(_, direction), let .bone(_, direction),
                 let .rising(direction): direction
            }
        }
    }

    /// A block as a shape arranges it: its size, the topic's own frame in
    /// it, and the top left of each child block, lane by lane. A bone also
    /// says where its foot is and what of it must keep clear of the next
    /// bone.
    struct Arrangement {
        var size: CGSize
        var frame: CGRect
        var places: [[CGPoint]]
        var anchor: CGPoint? = nil
        var bone: Bone? = nil
    }

    /// A block as the shape of the topic it is under sees it: its size, and
    /// for a shape that lays its children along a line, where the line
    /// meets it and what of it must keep clear.
    struct Extent {
        var size: CGSize
        /// The topic's own frame in the block, for a topic's block.
        var frame: CGRect?
        /// Where the line meets the block: a bone's foot on its spine, or for
        /// a group's block on a timeline or a fishbone, where the line meets
        /// the last topic in it.
        var anchor: CGPoint?
        /// A fishbone's child's bone.
        var bone: Bone?
    }

    /// A run of blocks made one: its size, each block's top left, and where
    /// the line it lies along meets it, for a timeline or a fishbone.
    struct Run {
        var size: CGSize
        var places: [CGPoint]
        var anchor: CGPoint?
    }

    /// What a bone's block holds, as a fishbone keeps bones clear of one
    /// another: which side of the spine it lies on, and its parts measured
    /// from its foot, forward being away from the fishbone's topic and down
    /// being down.
    struct Bone {
        var above: Bool
        var slabs: [Slab]
    }

    /// A part of a bone between two heights, its left and right edges each
    /// straight from its value at the top to its value at the bottom: a
    /// rect, or the bone's own line, which slants.
    struct Slab {
        var top: CGFloat
        var bottom: CGFloat
        var topLeft: CGFloat
        var bottomLeft: CGFloat
        var topRight: CGFloat
        var bottomRight: CGFloat

        init(_ rect: CGRect) {
            top = rect.minY
            bottom = rect.maxY
            topLeft = rect.minX
            bottomLeft = rect.minX
            topRight = rect.maxX
            bottomRight = rect.maxX
        }

        /// A straight line, from one point to another lower down.
        init(from upper: CGPoint, to lower: CGPoint) {
            top = upper.y
            bottom = lower.y
            topLeft = upper.x
            topRight = upper.x
            bottomLeft = lower.x
            bottomRight = lower.x
        }
    }

    /// One way of laying a topic's children out. A shape is a function from
    /// the topic's own size and its children's blocks to a block, with what
    /// the engine needs around it: how its lanes stack, so that groups in
    /// them are stacked the same way, what its children hang from, and the
    /// line to each child. A new shape is a new type returned by
    /// `shape(for:under:)`; nothing else changes.
    ///
    /// `arrange` is called for every topic that shows, a leaf and a folded
    /// topic too, which have no lanes or empty ones, and must give a block
    /// that holds at least `own`. It is sometimes called a second time with
    /// a larger `own`, the topic's frame grown to hold its fold dot, and
    /// must then treat `own` as the topic.
    protocol Shape {
        /// Which way the topic's children grow, and so where its fold dot
        /// is.
        var growth: MapGrowth { get }
        /// The way its children follow one another: down a column, or
        /// right or left along a row.
        var sequence: MapGrowth { get }
        /// How its children are laid one after another.
        var runKind: MapRun { get }
        /// How many lanes the children are sorted into: two for a map's
        /// centre, the right side then the left, and one for the rest.
        var lanes: Int { get }
        /// The way the children in a lane carry on growing, right or left.
        func direction(ofLane lane: Int) -> Direction
        /// How a lane, or a group in it, is stacked, and which way a
        /// summary's bracket points.
        func stacking(ofLane lane: Int, _ context: ShapeContext) -> Stacking
        /// What a child hangs from: `index` is its place among the lane's
        /// topics, `nil` for a summary's topic.
        func parent(ofChild index: Int?, inLane lane: Int) -> Parent
        /// What the topic's children inherit when they name no shape of
        /// their own, given the shape in effect at the topic.
        func handedDown(_ structure: MapStructure) -> MapStructure
        /// The topic's own frame and its children's blocks, lane by lane,
        /// arranged into one block.
        func arrange(own: CGSize, lanes: [[Extent]], _ context: ShapeContext) -> Arrangement
        /// A run of a lane's blocks made one, for a boundary or a summary.
        func run(_ pieces: [Extent], lane: Int, _ context: ShapeContext) -> Run
        /// Lines that reach no topic, a timeline's line or a fishbone's
        /// spine, in the block's coordinates, once the topic's frame in the
        /// block is settled.
        func lines(frame: CGRect, lanes: [[Extent]], places: [[CGPoint]], _ context: ShapeContext) -> [MapLine]
        /// The line from the topic to a child in a lane, or `nil` for a
        /// child that is joined to it by standing on its line.
        func line(from parent: CGRect, to child: CGRect, child id: String, lane: Int, _ context: ShapeContext) -> MapLine?
    }

    /// The shape a topic lays its children out in, from the shape in effect
    /// at it and what it hangs from. Under a parent whose children grow to a
    /// side, a tree to a side grows the way its parent does whatever side it
    /// names, so that it never grows back across the line to it, and a
    /// timeline or a fishbone is mirrored, its topic toward its parent.
    /// Under an org chart, and at a root, right and left mean what they say
    /// and a timeline's or a fishbone's topic is at the left. Only the root
    /// shown can have two sides.
    ///
    /// A timeline's child stands on its line, and anything growing to a
    /// side from it would lie along the line too, so it is a list growing
    /// away from the line unless it is an org chart, which grows down out of
    /// the way. A fishbone's child is always at the end of its bone, with
    /// its own topics along it, laid out in the shape it has.
    static func shape(for structure: MapStructure, under parent: Parent) -> any Shape {
        switch parent {
        case let .bone(above, direction):
            return BoneShape(direction: direction, above: above)
        case let .slot(above, direction):
            if structure == .org { return OrgChartShape(direction: direction) }
            return ListShape(direction: direction, vertical: above ? .up : .down, onLine: true)
        default:
            break
        }
        switch (structure, parent) {
        case (.map, .shownRoot): return TwoSidedShape()
        case let (.map, .side(direction)), let (.map, .row(direction)), let (.map, .rising(direction)),
             let (.right, .side(direction)), let (.left, .side(direction)),
             let (.right, .rising(direction)), let (.left, .rising(direction)):
            return SideTreeShape(direction: direction)
        case (.map, _), (.right, _): return SideTreeShape(direction: .right)
        case (.left, _): return SideTreeShape(direction: .left)
        case let (.timeline, .side(direction)), let (.timeline, .rising(direction)):
            return TimelineShape(direction: direction)
        case (.timeline, _): return TimelineShape(direction: .right)
        case let (.fishbone, .side(direction)), let (.fishbone, .rising(direction)):
            return FishboneShape(direction: direction)
        case (.fishbone, _): return FishboneShape(direction: .right)
        case (.org, _): return OrgChartShape(direction: parent.direction)
        case let (.tree, .rising(direction)): return ListShape(direction: direction, vertical: .up)
        case (.tree, _): return ListShape(direction: parent.direction)
        }
    }
}

extension MapLayout.Shape {
    /// Under a shape that grows down or up, a row; under one that grows to
    /// a side, that side.
    func parent(ofChild index: Int?, inLane lane: Int) -> MapLayout.Parent {
        let direction = direction(ofLane: lane)
        return growth == .down || growth == .up ? .row(direction) : .side(direction)
    }

    func handedDown(_ structure: MapStructure) -> MapStructure {
        structure
    }

    /// Stacked as the lane stacks.
    func run(_ pieces: [MapLayout.Extent], lane: Int, _ context: MapLayout.ShapeContext) -> MapLayout.Run {
        let stacked = stacking(ofLane: lane, context).stack(pieces.map(\.size))
        return MapLayout.Run(size: stacked.size, places: stacked.places, anchor: nil)
    }

    func lines(frame: CGRect, lanes: [[MapLayout.Extent]], places: [[CGPoint]],
               _ context: MapLayout.ShapeContext) -> [MapLine] {
        []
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
        /// Where a line it lies along meets it, and a bone's parts: see
        /// `Extent`.
        var anchor: CGPoint?
        var bone: Bone?
        /// Lines its shape draws that reach no topic.
        var lines: [MapLine] = []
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
        case boundary(id: String, titled: Bool)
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
        /// A fold dot: something under it, and not the centre, which never
        /// folds.
        var hasToggle: Bool { hasUnder && !isCentre }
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
        /// Boundary ids laid out already, so that two boundaries with one id,
        /// in a map that is not whole, do not both claim one frame.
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

        mutating func addRoot(_ id: String, structure: MapStructure, size: (String) -> CGSize) -> Int {
            shown.insert(id)
            return addNode(id, structure: structure, under: .shownRoot, size: size)
        }

        /// A floating topic's node, or `nil` for one shown already.
        mutating func addFloating(_ id: String, size: (String) -> CGSize) -> Int? {
            guard shown.insert(id).inserted else { return nil }
            let structure = document.topics[id]?.structure ?? .right
            return addNode(id, structure: structure, under: .floating, size: size)
        }

        private mutating func addNode(_ id: String, structure: MapStructure, under parent: Parent,
                                      size: (String) -> CGSize) -> Int {
            let asked = size(id)
            // A size that is no size is taken as none, so that nothing it
            // touches stops being a number.
            func held(_ value: CGFloat) -> CGFloat { value.isFinite ? max(0, value) : 0 }
            let shape = MapLayout.shape(for: structure, under: parent)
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

                let inherited = shape.handedDown(nodes[at].structure)
                var made: [Lane] = []
                for (lane, members) in lanes.enumerated() {
                    func child(_ id: String, at index: Int?) -> Int {
                        let own = document.topics[id]?.structure ?? inherited
                        let node = addNode(id, structure: own, under: shape.parent(ofChild: index, inLane: lane), size: size)
                        stack.append(node)
                        return node
                    }
                    var result = Lane()
                    result.members = members.enumerated().map { child($1, at: $0) }
                    var kept: [Group] = []
                    for (met, raw) in groups[lane].enumerated() {
                        let kind: Group.Kind
                        switch raw.kind {
                        case let .boundary(id, titled): kind = .boundary(id: id, titled: titled)
                        case let .summary(id): kind = .summary(node: child(id, at: nil))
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
                let context = context(at)
                var lanes: [[Piece]] = []
                for (index, lane) in node.lanes.enumerated() {
                    lanes.append(stackGroups(lane, shape: node.shape, context: context, lane: index))
                }
                let extents = lanes.map { $0.map { extent(of: $0.block) } }
                let sizes = extents.map { $0.map(\.size) }
                var arrangement = node.shape.arrange(own: node.size, lanes: extents, context)
                var frame = arrangement.frame
                if node.hasToggle {
                    // The dot must lie inside the block and clear of every
                    // child block. Where it does not, the shape is asked
                    // again with the topic and its dot as one box, and the
                    // topic is put back in its place in that box. Where it
                    // does, as for an unfolded tree to a side, nothing
                    // moves.
                    // A child block may be a boundary's, whose edge the dot
                    // keeps half the padding clear of, as of a topic.
                    let block = CGRect(origin: .zero, size: arrangement.size)
                    let dot = disc(of: frame, growth: node.shape.growth)
                    let room = dot.insetBy(dx: -metrics.boundaryPadding / 2, dy: -metrics.boundaryPadding / 2)
                    let children = zip(sizes, arrangement.places).flatMap { sizes, places in
                        zip(sizes, places).map { CGRect(origin: $1, size: $0) }
                    }
                    if !block.contains(dot) || children.contains(where: { Self.overlap($0, room) }) {
                        let own = CGRect(origin: .zero, size: node.size)
                        let box = own.union(disc(of: own, growth: node.shape.growth))
                        arrangement = node.shape.arrange(own: box.size, lanes: extents, context)
                        frame = CGRect(x: arrangement.frame.minX - box.minX, y: arrangement.frame.minY - box.minY,
                                       width: node.size.width, height: node.size.height)
                    }
                }
                var parts: [Part] = []
                for (index, pieces) in lanes.enumerated() {
                    for (piece, offset) in zip(pieces, arrangement.places[index]) {
                        parts.append(Part(block: piece.block, offset: offset, lane: index, joined: piece.joined))
                    }
                }
                let lines = node.shape.lines(frame: frame, lanes: extents, places: arrangement.places, context)
                blocks.append(Block(size: arrangement.size, node: at, frame: frame, parts: parts,
                                    anchor: arrangement.anchor, bone: arrangement.bone, lines: lines))
                nodes[at].block = blocks.count - 1
            }
        }

        /// A block as the shape above it sees it.
        private func extent(of index: Int) -> Extent {
            let block = blocks[index]
            return Extent(size: block.size, frame: block.node == nil ? nil : block.frame, anchor: block.anchor,
                          bone: block.bone)
        }

        /// A lane's pieces, each group's run made one block. The lane is read
        /// once with a stack of the groups open at each topic: a group opens
        /// at its first topic and, at its last, is closed into a block that
        /// takes its place in the group around it.
        private mutating func stackGroups(_ lane: Lane, shape: any Shape, context: ShapeContext, lane index: Int) -> [Piece] {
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
                    let block = groupBlock(lane.groups[group], pieces: top.pieces, shape: shape, context: context,
                                           lane: index)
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

        /// A group's block, added to the blocks. Its run is made as the
        /// shape makes a run of its lane; a boundary pads it, and a summary
        /// puts its bracket and its topic's block beyond it. Where the line
        /// meets the run, it meets the group.
        private mutating func groupBlock(_ group: Group, pieces: [Piece], shape: any Shape, context: ShapeContext,
                                         lane: Int) -> Int {
            let run = shape.run(pieces.map { extent(of: $0.block) }, lane: lane, context)
            var parts = zip(pieces, run.places).map { piece, offset in
                Part(block: piece.block, offset: offset, lane: lane, joined: piece.joined)
            }
            func moved(_ point: CGPoint?, by offset: CGPoint) -> CGPoint? {
                point.map { CGPoint(x: $0.x + offset.x, y: $0.y + offset.y) }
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
                block = Block(size: size, parts: parts, mark: .boundary(id: id, titled: titled),
                              anchor: moved(run.anchor, by: CGPoint(x: room, y: top)))
            case let .summary(node):
                let topic = nodes[node].block
                let summary = shape.stacking(ofLane: lane, context).summarize(run: run.size, topic: blocks[topic].size, metrics)
                for index in parts.indices {
                    parts[index].offset.x += summary.run.x
                    parts[index].offset.y += summary.run.y
                }
                parts.append(Part(block: topic, offset: summary.topic, lane: lane, joined: false))
                block = Block(size: summary.size, parts: parts, mark: .brace(topic: nodes[node].id, summary.brace),
                              anchor: moved(run.anchor, by: summary.run))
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
                    layout.sequence[node.id] = node.shape.sequence
                    layout.runs[node.id] = node.shape.runKind
                    if node.hasToggle { layout.toggles[node.id] = toggle(of: frame, growth: node.shape.growth) }
                    if let owner, joined,
                        var line = nodes[owner].shape.line(from: placed[owner], to: frame, child: node.id, lane: lane,
                                                           context(owner)) {
                        line.from = nodes[owner].id
                        layout.lines.append(line)
                    }
                    for line in block.lines {
                        var placedLine = line
                        placedLine.from = node.id
                        placedLine.points = line.points.map { CGPoint(x: $0.x + origin.x, y: $0.y + origin.y) }
                        layout.lines.append(placedLine)
                    }
                    inside = at
                } else if let mark = block.mark {
                    switch mark {
                    case let .boundary(id, titled):
                        layout.boundaries[id] = CGRect(origin: origin, size: block.size)
                        if titled { layout.titledBoundaries.insert(id) }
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

        /// The fold dot of a topic with this frame.
        private func disc(of frame: CGRect, growth: MapGrowth) -> CGRect {
            let middle = toggle(of: frame, growth: growth)
            let radius = metrics.foldDotRadius
            return CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius)
        }

        /// Two rects that share more than an edge.
        static func overlap(_ one: CGRect, _ other: CGRect) -> Bool {
            let shared = one.intersection(other)
            return !shared.isNull && shared.width > 0 && shared.height > 0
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
