import CoreGraphics
import Foundation
import Testing

@testable import HeraclesApp

/// A document of topics, each given as its attributes, and other nodes after.
private func mapJSON(_ topics: [String], _ others: [String] = []) -> String {
    let nodes = topics.map { #"{"type": "mindTopic", "attrs": {\#($0)}}"# } + others
    return #"{"type": "doc", "content": ["# + nodes.joined(separator: ",") + "]}"
}

/// Ids made by counting, `n1`, `n2` and so on.
private final class Counter {
    var count = 0
    func next() -> String {
        count += 1
        return "n\(count)"
    }
}

private func read(_ json: String) throws -> MindMapDocument {
    try #require(MindMapDocument(json: json))
}

/// Every topic 80 by 30, unless a test says otherwise.
private func layOut(_ map: MindMapDocument, root: String? = nil) -> MapLayout {
    MapLayout.make(map, root: root) { _ in CGSize(width: 80, height: 30) }
}

private func near(_ a: CGFloat, _ b: CGFloat) -> Bool {
    abs(a - b) < 0.001
}

private func near(_ a: CGPoint, _ b: CGPoint) -> Bool {
    near(a.x, b.x) && near(a.y, b.y)
}

/// A centre `c` of the given shape with three children, the first with
/// three of its own.
private func threeAndThree(_ structure: MapStructure) throws -> MindMapDocument {
    try read(mapJSON([
        #""id": "c", "structure": "\#(structure.rawValue)""#,
        #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#, #""id": "a2", "parent": "a""#,
        #""id": "a3", "parent": "a""#, #""id": "b", "parent": "c""#, #""id": "d", "parent": "c""#,
    ]))
}

struct MapLayoutTests {
    // MARK: Shapes

    @Test func theRootIsCentredOnTheOrigin() throws {
        for structure in MapStructure.allCases {
            let layout = layOut(try threeAndThree(structure))
            let centre = try #require(layout.frames["c"])
            #expect(near(centre.midX, 0) && near(centre.midY, 0), "\(structure)")
            #expect(layout.frames.count == 7, "\(structure)")
            #expect(layout.order.first == "c", "\(structure)")
        }
    }

    @Test func aTreeToTheRightStacksChildrenInOrderAndStandsTheParentAtTheirMiddle() throws {
        let mains = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
            #""id": "d", "parent": "c""#,
        ]))
        let layout = layOut(mains)
        #expect(layout.frames["c"] == CGRect(x: -40, y: -15, width: 80, height: 30))
        // 80/2 + 56 from the middle of the centre, 30 tall and 18 between.
        #expect(layout.frames["a"] == CGRect(x: 96, y: -63, width: 80, height: 30))
        #expect(layout.frames["b"] == CGRect(x: 96, y: -15, width: 80, height: 30))
        #expect(layout.frames["d"] == CGRect(x: 96, y: 33, width: 80, height: 30))
        #expect(layout.order == ["c", "a", "b", "d"])
        #expect(layout.growth["c"] == .right && layout.growth["a"] == .right)

        let deeper = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
            #""id": "a2", "parent": "a""#, #""id": "a3", "parent": "a""#,
        ]))
        let under = layOut(deeper)
        // The column under `a` is 3 × 30 + 2 × 10 tall, and `a` stands at
        // its middle; the children start 40 from `a`'s right edge.
        #expect(under.frames["a"] == CGRect(x: 96, y: -15, width: 80, height: 30))
        #expect(under.frames["a1"] == CGRect(x: 216, y: -55, width: 80, height: 30))
        #expect(under.frames["a2"] == CGRect(x: 216, y: -15, width: 80, height: 30))
        #expect(under.frames["a3"] == CGRect(x: 216, y: 25, width: 80, height: 30))
        #expect(under.order == ["c", "a", "a1", "a2", "a3"])
        let line = try #require(under.lines.first { $0.topic == "a1" })
        #expect(line.kind == .curve && line.growth == .right)
        // The child stands at the column's edge, so the turn is the end.
        #expect(line.points == [CGPoint(x: 176, y: 0), CGPoint(x: 216, y: -40), CGPoint(x: 216, y: -40)])
        #expect(under.toggles["a"] == CGPoint(x: 189, y: 0))
        #expect(under.toggles["a1"] == nil)
    }

    @Test func theLeftIsTheRightMirrored() throws {
        let right = layOut(try threeAndThree(.right))
        let left = layOut(try threeAndThree(.left))
        #expect(Set(left.frames.keys) == Set(right.frames.keys))
        for (id, frame) in right.frames {
            let mirrored = try #require(left.frames[id])
            #expect(near(mirrored.midX, -frame.midX) && near(mirrored.midY, frame.midY), "\(id)")
            #expect(mirrored.size == frame.size)
        }
        #expect(left.growth["a"] == .left)
        let line = try #require(left.lines.first { $0.topic == "a1" })
        #expect(line.growth == .left)
        #expect(near(line.points[0].x, -176))
    }

    @Test func aMapPutsRightOnTheRightAndLeftOnTheLeftAndKeepsEachSidesOrder() throws {
        let map = try read(mapJSON([
            #""id": "c""#, #""id": "r1", "parent": "c", "side": "right""#,
            #""id": "l1", "parent": "c", "side": "left""#, #""id": "r2", "parent": "c", "side": "right""#,
            #""id": "l2", "parent": "c", "side": "left""#, #""id": "l11", "parent": "l1""#,
        ]))
        let layout = layOut(map)
        let r1 = try #require(layout.frames["r1"]), r2 = try #require(layout.frames["r2"])
        let l1 = try #require(layout.frames["l1"]), l2 = try #require(layout.frames["l2"])
        let l11 = try #require(layout.frames["l11"])
        #expect(r1.minX == 96 && r2.minX == 96 && r1.maxY < r2.minY)
        #expect(l1.maxX == -96 && l2.maxX == -96 && l1.maxY < l2.minY)
        // Below a main topic on the left, children grow on to the left.
        #expect(l11.maxX == l1.minX - 40)
        #expect(layout.growth["l1"] == .left && layout.growth["r1"] == .right)
        #expect(layout.order == ["c", "r1", "r2", "l1", "l11", "l2"])
        let line = try #require(layout.lines.first { $0.topic == "l1" })
        #expect(line.growth == .left && line.points.first == CGPoint(x: -40, y: 0))
    }

    @Test func aTopicWithNoSideGoesToTheLighterSide() throws {
        let map = try read(mapJSON([
            #""id": "c""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
            #""id": "d", "parent": "c""#, #""id": "e", "parent": "c", "side": "left""#, #""id": "f", "parent": "c""#,
        ]))
        let layout = layOut(map)
        // a right, b left, d right, e left as it says, f right on a tie.
        for id in ["a", "d", "f"] { #expect((layout.frames[id]?.minX ?? 0) > 0, "\(id)") }
        for id in ["b", "e"] { #expect((layout.frames[id]?.maxX ?? 0) < 0, "\(id)") }
        #expect(layout.order == ["c", "a", "d", "f", "b", "e"])
    }

    @Test func anOrgChartPutsChildrenInARowBelow() throws {
        let map = try read(mapJSON([
            #""id": "c", "structure": "org""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
            #""id": "d", "parent": "c""#,
        ]))
        let layout = layOut(map)
        // A row 3 × 80 + 2 × 16 wide under the middle of the centre, 40 below.
        #expect(layout.frames["a"] == CGRect(x: -136, y: 55, width: 80, height: 30))
        #expect(layout.frames["b"] == CGRect(x: -40, y: 55, width: 80, height: 30))
        #expect(layout.frames["d"] == CGRect(x: 56, y: 55, width: 80, height: 30))
        #expect(layout.growth["c"] == .down && layout.growth["a"] == .down)
        let line = try #require(layout.lines.first { $0.topic == "a" })
        #expect(line.kind == .elbow && line.growth == .down)
        #expect(line.points == [CGPoint(x: 0, y: 15), CGPoint(x: 0, y: 35), CGPoint(x: -96, y: 35), CGPoint(x: -96, y: 55)])
        // The centre never folds, and has no fold dot.
        #expect(layout.toggles["c"] == nil)
    }

    @Test func aListIndentsEachLevel() throws {
        let map = try read(mapJSON([
            #""id": "c", "structure": "tree""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
            #""id": "b", "parent": "c""#,
        ]))
        let layout = layOut(map)
        #expect(layout.frames["a"] == CGRect(x: -18, y: 21, width: 80, height: 30))
        #expect(layout.frames["a1"] == CGRect(x: 4, y: 57, width: 80, height: 30))
        #expect(layout.frames["b"] == CGRect(x: -18, y: 93, width: 80, height: 30))
        #expect(layout.order == ["c", "a", "a1", "b"])
        let line = try #require(layout.lines.first { $0.topic == "a" })
        #expect(line.kind == .elbow)
        #expect(line.points == [CGPoint(x: -29, y: 15), CGPoint(x: -29, y: 36), CGPoint(x: -18, y: 36)])

        // Under a topic that grows left, a list is mirrored.
        let mirrored = try read(mapJSON([
            #""id": "c", "structure": "left""#, #""id": "a", "parent": "c", "structure": "tree""#,
            #""id": "a1", "parent": "a""#,
        ]))
        let left = layOut(mirrored)
        let a = try #require(left.frames["a"]), a1 = try #require(left.frames["a1"])
        #expect(a1.maxX == a.maxX - 22 && a1.minY == a.maxY + 6)
        let mirroredLine = try #require(left.lines.first { $0.topic == "a1" })
        #expect(mirroredLine.points.first == CGPoint(x: a.maxX - 11, y: a.maxY))
        #expect(mirroredLine.points.last == CGPoint(x: a1.maxX, y: a1.midY))
    }

    @Test func aBranchCanHaveAnotherShape() throws {
        let map = try read(mapJSON([
            #""id": "c""#, #""id": "a", "parent": "c", "side": "right", "structure": "org""#,
            #""id": "a1", "parent": "a""#, #""id": "a2", "parent": "a""#, #""id": "b", "parent": "c", "side": "left""#,
        ]))
        let layout = layOut(map)
        let a = try #require(layout.frames["a"])
        let a1 = try #require(layout.frames["a1"]), a2 = try #require(layout.frames["a2"])
        // The branch's block starts 56 from the centre, with `a` over the
        // middle of its row.
        #expect(a1.minX == 96)
        #expect(a1.minY == a.maxY + 40 && a2.minY == a.maxY + 40)
        #expect(a2.minX == a1.maxX + 16)
        #expect(near(a.midX, (a1.minX + a2.maxX) / 2))
        #expect(layout.growth["a"] == .down)
        #expect(layout.lines.first { $0.topic == "a1" }?.kind == .elbow)
        #expect(layout.lines.first { $0.topic == "a" }?.kind == .curve)
        #expect((layout.frames["b"]?.maxX ?? 0) < 0)
    }

    @Test func aFoldedTopicShowsNothingUnderIt() throws {
        let map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c", "folded": true"#,
            #""id": "a1", "parent": "a""#, #""id": "a11", "parent": "a1""#, #""id": "s", "parent": "a", "summary": ["a1"]"#,
            #""id": "b", "parent": "c", "folded": true"#,
        ]))
        let layout = layOut(map)
        #expect(Set(layout.frames.keys) == ["c", "a", "b"])
        #expect(layout.order == ["c", "a", "b"])
        #expect(!layout.lines.contains { ["a1", "a11", "s"].contains($0.topic) })
        #expect(layout.braces.isEmpty)
        let a = try #require(layout.frames["a"])
        #expect(layout.toggles["a"] == CGPoint(x: a.maxX + 13, y: a.midY))
        // Stored folded with nothing under it, `b` is a leaf.
        #expect(layout.toggles["b"] == nil)
        #expect(Set(layout.toggles.keys) == ["a"])
    }

    @Test func aTreeToASideNeverGrowsBackTowardItsParent() throws {
        let map = try read(mapJSON([
            #""id": "c""#, #""id": "r", "parent": "c", "side": "right""#,
            #""id": "l", "parent": "c", "side": "left", "structure": "right""#, #""id": "l1", "parent": "l""#,
            #""id": "l11", "parent": "l1""#, #""id": "l2", "parent": "l""#,
            #""id": "r2", "parent": "c", "side": "right", "structure": "left""#, #""id": "r21", "parent": "r2""#,
            #""id": "r22", "parent": "r2""#,
        ]))
        let layout = layOut(map)
        let l = try #require(layout.frames["l"]), r2 = try #require(layout.frames["r2"])
        #expect(layout.growth["l"] == .left && layout.growth["r2"] == .right)
        for id in ["l1", "l2"] { #expect((layout.frames[id]?.maxX ?? .infinity) <= l.minX - 40, "\(id)") }
        for id in ["r21", "r22"] { #expect((layout.frames[id]?.minX ?? -.infinity) >= r2.maxX + 40, "\(id)") }
        let toL = try #require(layout.lines.first { $0.topic == "l" })
        #expect(toL.points.last == CGPoint(x: l.maxX, y: l.midY))
        try Self.expectClear(toL, of: ["l1", "l11", "l2"], in: layout)
        let toR2 = try #require(layout.lines.first { $0.topic == "r2" })
        #expect(toR2.points.last == CGPoint(x: r2.minX, y: r2.midY))
        try Self.expectClear(toR2, of: ["r21", "r22"], in: layout)

        // A tree to the right inside a list under a topic growing left.
        let list = try read(mapJSON([
            #""id": "c", "structure": "left""#, #""id": "a", "parent": "c", "structure": "tree""#,
            #""id": "a1", "parent": "a", "structure": "right""#, #""id": "a11", "parent": "a1""#,
            #""id": "a2", "parent": "a""#,
        ]))
        let listed = layOut(list)
        let a = try #require(listed.frames["a"]), a1 = try #require(listed.frames["a1"])
        let a11 = try #require(listed.frames["a11"])
        #expect(a1.maxX == a.maxX - 22)
        #expect(listed.growth["a1"] == .left && a11.maxX == a1.minX - 40)
        let toA1 = try #require(listed.lines.first { $0.topic == "a1" })
        #expect(toA1.points.last == CGPoint(x: a1.maxX, y: a1.midY))
        try Self.expectClear(toA1, of: ["a11"], in: listed)
    }

    @Test func underAnOrgChartATreeGoesTheWayItSays() throws {
        let map = try read(mapJSON([
            #""id": "c", "structure": "org""#, #""id": "a", "parent": "c", "structure": "left""#,
            #""id": "a1", "parent": "a""#, #""id": "b", "parent": "c", "structure": "right""#, #""id": "b1", "parent": "b""#,
        ]))
        let layout = layOut(map)
        let a = try #require(layout.frames["a"]), a1 = try #require(layout.frames["a1"])
        let b = try #require(layout.frames["b"]), b1 = try #require(layout.frames["b1"])
        #expect(layout.growth["a"] == .left && a1.maxX == a.minX - 40)
        #expect(layout.growth["b"] == .right && b1.minX == b.maxX + 40)
        #expect(layout.lines.first { $0.topic == "a" }?.points.last == CGPoint(x: a.midX, y: a.minY))
        #expect(layout.lines.first { $0.topic == "a1" }?.points.first == CGPoint(x: a.minX, y: a.midY))
    }

    @Test func aLineNamesTheTopicItLeaves() throws {
        let tree = layOut(try threeAndThree(.map))
        for line in tree.lines {
            let topic = try #require(line.topic)
            #expect(line.from == (topic.hasPrefix("a") && topic != "a" ? "a" : "c"), "\(topic)")
        }
        // A spine and a timeline's line name their head.
        for structure in [MapStructure.fishbone, .timeline] {
            let lined = layOut(try threeAndThree(structure))
            let own = lined.lines.filter { $0.topic == nil }
            #expect(!own.isEmpty, "\(structure)")
            #expect(own.contains { $0.from == "c" }, "\(structure)")
            for line in own { #expect(line.from == "c" || line.from == "a", "\(structure)") }
        }
    }

    @Test func aLineToAnOrgTopicInAColumnGoesRoundItsRow() throws {
        let map = try read(mapJSON([
            #""id": "c", "structure": "right""#,
            #""id": "o1", "parent": "c", "structure": "org""#, #""id": "o11", "parent": "o1""#,
            #""id": "o12", "parent": "o1""#, #""id": "o13", "parent": "o1""#,
            #""id": "m", "parent": "c""#,
            #""id": "o2", "parent": "c", "structure": "org""#, #""id": "o21", "parent": "o2""#,
            #""id": "o22", "parent": "o2""#, #""id": "o23", "parent": "o2""#,
        ]))
        let layout = layOut(map)
        // Each org block is 272 wide and 100 tall, its topic over the middle
        // of its row; the column is 100 + 18 + 30 + 18 + 100 tall.
        #expect(layout.frames["o1"] == CGRect(x: 192, y: -133, width: 80, height: 30))
        #expect(layout.frames["m"] == CGRect(x: 96, y: -15, width: 80, height: 30))
        #expect(layout.frames["o2"] == CGRect(x: 192, y: 33, width: 80, height: 30))
        // A curve that bends inside the 56 from the centre and turns at the
        // column's edge level with the topic, then runs level, above its row.
        let above = try #require(layout.lines.first { $0.topic == "o1" })
        #expect(above.kind == .curve && above.growth == .right)
        #expect(above.points == [CGPoint(x: 40, y: 0), CGPoint(x: 96, y: -118), CGPoint(x: 192, y: -118)])
        let below = try #require(layout.lines.first { $0.topic == "o2" })
        #expect(below.points == [CGPoint(x: 40, y: 0), CGPoint(x: 96, y: 48), CGPoint(x: 192, y: 48)])
        let level = try #require(layout.lines.first { $0.topic == "m" })
        #expect(level.kind == .curve && level.points == [CGPoint(x: 40, y: 0), CGPoint(x: 96, y: 0), CGPoint(x: 96, y: 0)])
        try Self.expectClear(above, of: ["o11", "o12", "o13", "m", "o2", "o21", "o22", "o23"], in: layout)
        try Self.expectClear(below, of: ["o11", "o12", "o13", "m", "o1", "o21", "o22", "o23"], in: layout)

        // Under a list, the line goes down and across at the org topic's
        // middle height, above the row that sticks out toward the list.
        let list = try read(mapJSON([
            #""id": "c", "structure": "tree""#, #""id": "a", "parent": "c", "structure": "org""#,
            #""id": "a1", "parent": "a""#, #""id": "a2", "parent": "a""#, #""id": "a3", "parent": "a""#,
        ]))
        let listed = layOut(list)
        #expect(listed.frames["a"] == CGRect(x: 78, y: 21, width: 80, height: 30))
        #expect(listed.frames["a1"]?.minX == -18)
        let down = try #require(listed.lines.first { $0.topic == "a" })
        #expect(down.points == [CGPoint(x: -29, y: 15), CGPoint(x: -29, y: 36), CGPoint(x: 78, y: 36)])
        try Self.expectClear(down, of: ["a1", "a2", "a3"], in: listed)
    }

    @Test func aCurveBendsWhollyInsideTheGap() throws {
        let map = try read(mapJSON([
            #""id": "c""#, #""id": "a", "parent": "c", "side": "right""#, #""id": "a1", "parent": "a""#,
            #""id": "a2", "parent": "a""#, #""id": "a3", "parent": "a""#, #""id": "b", "parent": "c", "side": "left""#,
            #""id": "b1", "parent": "b""#, #""id": "b2", "parent": "b""#, #""id": "d", "parent": "c", "side": "right""#,
        ]))
        let layout = layOut(map)
        let curves = layout.lines.filter { $0.kind == .curve }
        #expect(curves.count == 8)
        for line in curves {
            let start = line.points[0], turn = line.points[1], end = line.points[2]
            #expect(turn.y == end.y)
            let path = line.path()
            #expect(path.first == start && path.last == end)
            let bend = path.prefix { $0 != turn } + [turn]
            for point in bend {
                #expect(point.x >= min(start.x, turn.x) - 0.001 && point.x <= max(start.x, turn.x) + 0.001,
                        "\(line.topic ?? ""): \(point) is outside the gap")
                #expect(point.y >= min(start.y, turn.y) - 0.001 && point.y <= max(start.y, turn.y) + 0.001)
            }
        }
        // The gap is 56 from the centre, 40 from any other topic.
        let toA = try #require(layout.lines.first { $0.topic == "a" })
        #expect(toA.points[1].x - toA.points[0].x == 56)
        let toB1 = try #require(layout.lines.first { $0.topic == "b1" })
        #expect(toB1.points[0].x - toB1.points[1].x == 40)
    }

    @Test func aTimelinePutsChildrenAlongALineAndTheirListsAboveAndBelowInTurn() throws {
        let map = try read(mapJSON([
            #""id": "c", "structure": "timeline""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
            #""id": "a2", "parent": "a""#, #""id": "b", "parent": "c""#, #""id": "b1", "parent": "b""#,
            #""id": "d", "parent": "c""#,
        ]))
        let layout = layOut(map)
        // The centre at the left, its children 32 apart along the line at
        // its middle height, each centred on it.
        #expect(layout.frames["c"] == CGRect(x: -40, y: -15, width: 80, height: 30))
        #expect(layout.frames["a"] == CGRect(x: 72, y: -15, width: 80, height: 30))
        #expect(layout.frames["b"] == CGRect(x: 206, y: -15, width: 80, height: 30))
        #expect(layout.frames["d"] == CGRect(x: 340, y: -15, width: 80, height: 30))
        // The first child's list hangs below it, 14 beyond its fold dot's
        // room; the second's rises above it.
        #expect(layout.frames["a1"] == CGRect(x: 94, y: 49, width: 80, height: 30))
        #expect(layout.frames["a2"] == CGRect(x: 94, y: 85, width: 80, height: 30))
        #expect(layout.frames["b1"] == CGRect(x: 228, y: -79, width: 80, height: 30))
        #expect(layout.order == ["c", "a", "a1", "a2", "b", "b1", "d"])
        #expect(layout.growth["c"] == .right && layout.growth["a"] == .down && layout.growth["b"] == .up)
        #expect(layout.toggles["a"] == CGPoint(x: 112, y: 28) && layout.toggles["b"] == CGPoint(x: 246, y: -28))

        // One line, reaching no topic of its own, from the centre to the
        // last child; the children stand on it with no line of their own.
        let line = try #require(layout.lines.first { $0.topic == nil })
        #expect(line.kind == .straight && line.points == [CGPoint(x: 40, y: 0), CGPoint(x: 340, y: 0)])
        #expect(!layout.lines.contains { ["a", "b", "d"].contains($0.topic) })
        let toA1 = try #require(layout.lines.first { $0.topic == "a1" })
        #expect(toA1.kind == .elbow && toA1.growth == .down)
        #expect(toA1.points == [CGPoint(x: 83, y: 15), CGPoint(x: 83, y: 64), CGPoint(x: 94, y: 64)])
        // Above the line the elbow goes up from the child's top edge.
        let toB1 = try #require(layout.lines.first { $0.topic == "b1" })
        #expect(toB1.kind == .elbow && toB1.growth == .up)
        #expect(toB1.points == [CGPoint(x: 217, y: -15), CGPoint(x: 217, y: -64), CGPoint(x: 228, y: -64)])

        // A list above the line has its last row nearest the line.
        let two = try read(mapJSON([
            #""id": "c", "structure": "timeline""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
            #""id": "b1", "parent": "b""#, #""id": "b2", "parent": "b""#,
        ]))
        let rising = layOut(two)
        let b = try #require(rising.frames["b"])
        let b1 = try #require(rising.frames["b1"]), b2 = try #require(rising.frames["b2"])
        #expect(b1.maxY + 6 == b2.minY && b2.maxY < b.minY)

        // On the left of a map it is mirrored, its head toward the centre.
        let left = try read(mapJSON([
            #""id": "c""#, #""id": "t", "parent": "c", "side": "left", "structure": "timeline""#,
            #""id": "t1", "parent": "t""#, #""id": "t2", "parent": "t""#,
        ]))
        let mirrored = layOut(left)
        let t = try #require(mirrored.frames["t"]), t1 = try #require(mirrored.frames["t1"])
        let t2 = try #require(mirrored.frames["t2"])
        #expect(t1.maxX == t.minX - 32 && t2.maxX == t1.minX - 32 && t1.midY == t.midY && t2.midY == t.midY)
        let mirroredLine = try #require(mirrored.lines.first { $0.topic == nil })
        #expect(mirroredLine.points == [CGPoint(x: t.minX, y: t.midY), CGPoint(x: t2.maxX, y: t2.midY)])
    }

    @Test func aFishbonePutsBonesAboveAndBelowInTurnAndNoBoneStartsBeforeTheLast() throws {
        let map = try read(mapJSON([
            #""id": "c", "structure": "fishbone""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
            #""id": "b", "parent": "c""#, #""id": "d", "parent": "c""#, #""id": "d1", "parent": "d""#,
            #""id": "d2", "parent": "d""#, #""id": "e", "parent": "c""#,
        ]))
        let layout = layOut(map)
        #expect(layout.frames["c"] == CGRect(x: -40, y: -15, width: 80, height: 30))
        let slant = 1 / tan(CGFloat.pi / 3)
        var feet: [CGFloat] = []
        for (index, id) in ["a", "b", "d", "e"].enumerated() {
            let frame = try #require(layout.frames[id])
            let bone = try #require(layout.lines.first { $0.topic == id })
            let above = index % 2 == 0
            #expect(bone.kind == .straight && bone.growth == (above ? .up : .down), "\(id)")
            // It leaves the spine and reaches the middle of the topic's edge
            // toward the spine, slanting away from the head at 60 degrees.
            let foot = bone.points[0], tip = bone.points[1]
            #expect(foot.y == 0, "\(id)")
            #expect(tip == CGPoint(x: frame.midX, y: above ? frame.maxY : frame.minY), "\(id)")
            #expect(near((tip.x - foot.x) / abs(tip.y - foot.y), slant), "\(id)")
            #expect(above ? frame.maxY <= -28 : frame.minY >= 28, "\(id)")
            feet.append(foot.x)
            #expect(layout.growth[id] == (above ? .up : .down))
        }
        // The first bone clears the centre by 28, and none starts before
        // the one before it.
        #expect(feet[0] >= 40 + 28)
        #expect(zip(feet, feet.dropFirst()).allSatisfy { $0 <= $1 }, "\(feet)")
        let spine = try #require(layout.lines.first { $0.topic == nil })
        #expect(spine.kind == .straight && spine.points == [CGPoint(x: 40, y: 0), CGPoint(x: feet[3], y: 0)])
        #expect(layout.growth["c"] == .right)

        // A bone's topics are rows along it, between the spine and its
        // topic, each joined by a rib of 16, read from the top.
        let a = try #require(layout.frames["a"]), a1 = try #require(layout.frames["a1"])
        #expect(a1.minY > a.maxY && a1.maxY <= -16)
        let rib = try #require(layout.lines.first { $0.topic == "a1" })
        #expect(rib.kind == .straight && rib.growth == .right)
        #expect(rib.points[1] == CGPoint(x: a1.minX, y: a1.midY))
        #expect(near(rib.points[1].x - rib.points[0].x, 16) && rib.points[0].y == a1.midY)
        let boneA = try #require(layout.lines.first { $0.topic == "a" })
        // The rib starts on the bone.
        let along = (boneA.points[1].y - rib.points[0].y) / (boneA.points[1].y - boneA.points[0].y)
        #expect(near(rib.points[0].x, boneA.points[1].x + (boneA.points[0].x - boneA.points[1].x) * along))
        let d = try #require(layout.frames["d"])
        let d1 = try #require(layout.frames["d1"]), d2 = try #require(layout.frames["d2"])
        #expect(d1.maxY + 10 == d2.minY && d2.maxY <= -16 && d1.minY >= d.maxY + 10)
        // Bones on one side keep 28 clear: `d` starts to the right of all
        // of `a`.
        #expect(d1.minX >= a1.maxX + 28 || d1.minY >= a1.maxY + 28)
        #expect(layout.toggles["a"] == CGPoint(x: a.midX, y: a.minY - 13))

        // On the left of a map it is mirrored, its head toward the centre.
        let left = try read(mapJSON([
            #""id": "c""#, #""id": "f", "parent": "c", "side": "left", "structure": "fishbone""#,
            #""id": "f1", "parent": "f""#, #""id": "f11", "parent": "f1""#, #""id": "f2", "parent": "f""#,
        ]))
        let mirrored = layOut(left)
        let f = try #require(mirrored.frames["f"]), f1 = try #require(mirrored.frames["f1"])
        let f11 = try #require(mirrored.frames["f11"])
        #expect(f1.maxX < f.minX && f1.maxY <= f.midY - 28)
        #expect(f11.maxX < f1.midX)
        let mirroredSpine = try #require(mirrored.lines.first { $0.topic == nil })
        #expect(mirroredSpine.points[0] == CGPoint(x: f.minX, y: f.midY) && mirroredSpine.points[1].x < f.minX - 28)
        let mirroredRib = try #require(mirrored.lines.first { $0.topic == "f11" })
        #expect(mirroredRib.growth == .left && mirroredRib.points[1] == CGPoint(x: f11.maxX, y: f11.midY))
    }

    @Test func aBoundaryOrASummaryOfATimelinesChildrenHoldsTheirBlocks() throws {
        let counter = Counter()
        var map = try read(mapJSON([
            #""id": "c", "structure": "timeline""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
            #""id": "b", "parent": "c""#, #""id": "b1", "parent": "b""#, #""id": "d", "parent": "c""#,
        ]))
        let addedBoundary = map.addBoundary(around: ["a"], newID: counter.next)
        let addedSummary = map.addSummary(of: ["a", "b"], newID: counter.next)
        let boundary = try #require(addedBoundary), summary = try #require(addedSummary)
        let layout = layOut(map)
        let a = try #require(layout.frames["a"]), b = try #require(layout.frames["b"]), d = try #require(layout.frames["d"])
        let a1 = try #require(layout.frames["a1"]), b1 = try #require(layout.frames["b1"])
        // Still on the line, in order.
        #expect(a.midY == 0 && b.midY == 0 && d.midY == 0 && a.maxX < b.minX && b.maxX < d.minX)
        // The frame is the union of the child's block padded by 10.
        let frame = try #require(layout.boundaries[boundary])
        #expect(frame == a.union(a1).insetBy(dx: -10, dy: -10))
        // The bracket lies above the union of what it sums up, the frame
        // too, with its topic over it.
        let brace = try #require(layout.braces[summary]), topic = try #require(layout.frames[summary])
        #expect(brace.growth == .up && brace.from.y == brace.to.y)
        #expect(brace.from.y == min(frame.minY, b1.minY))
        #expect(brace.from.x == frame.minX && brace.to.x == b1.maxX)
        #expect(topic.maxY == brace.from.y - 24)
        #expect(near(topic.midX, (brace.from.x + brace.to.x) / 2))
        #expect(!layout.lines.contains { $0.topic == summary })
    }

    // MARK: The outline

    @Test func theOutlineIsRowsIndentedByDepth() throws {
        let map = try read(mapJSON([
            #""id": "c""#, #""id": "a", "parent": "c", "side": "left""#, #""id": "a1", "parent": "a""#,
            #""id": "b", "parent": "c""#, #""id": "b1", "parent": "b""#,
        ]))
        var asked: [String: Int] = [:]
        let layout = MapLayout.make(map, outlineWidth: 500) { id in
            asked[id, default: 0] += 1
            return id == "c" ? CGSize(width: 100, height: 40) : CGSize(width: 80, height: 30)
        }
        #expect(layout.frames["c"] == CGRect(x: 0, y: 0, width: 100, height: 40))
        #expect(layout.frames["a"] == CGRect(x: 22, y: 46, width: 80, height: 30))
        #expect(layout.frames["a1"] == CGRect(x: 44, y: 82, width: 80, height: 30))
        #expect(layout.frames["b"] == CGRect(x: 22, y: 118, width: 80, height: 30))
        #expect(layout.frames["b1"] == CGRect(x: 44, y: 154, width: 80, height: 30))
        #expect(layout.order == ["c", "a", "a1", "b", "b1"])
        #expect(asked.count == 5 && asked.values.allSatisfy { $0 == 1 })
        #expect(layout.lines.isEmpty && layout.boundaries.isEmpty && layout.braces.isEmpty && layout.rule == nil)
        #expect(layout.toggles == ["a": CGPoint(x: 9, y: 61), "b": CGPoint(x: 9, y: 133)])
        #expect(layout.growth.count == 5 && layout.growth.values.allSatisfy { $0 == .down })

        // Folded, a topic hides what is under it; a branch shown alone is
        // the list's first row.
        var folded = map
        folded.setFolded(["a"], true)
        let shorter = MapLayout.make(folded, outlineWidth: 500) { _ in CGSize(width: 80, height: 30) }
        #expect(shorter.order == ["c", "a", "b", "b1"])
        #expect(shorter.frames["b"] == CGRect(x: 22, y: 72, width: 80, height: 30))
        let branch = MapLayout.make(map, root: "b", outlineWidth: 500) { _ in CGSize(width: 80, height: 30) }
        #expect(branch.order == ["b", "b1"])
        #expect(branch.frames["b"] == CGRect(x: 0, y: 0, width: 80, height: 30))
        #expect(branch.frames["b1"] == CGRect(x: 22, y: 36, width: 80, height: 30))
    }

    @Test func theOutlineListsASummaryAfterItsRunAndFloatingTopicsUnderARule() throws {
        let counter = Counter()
        var map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#, #""id": "b1", "parent": "b""#,
            #""id": "d", "parent": "c""#,
        ]))
        let addedSummary = map.addSummary(of: ["a", "b"], newID: counter.next)
        let summary = try #require(addedSummary)
        let addedUnder = map.addChild(of: summary, newID: counter.next)
        let underSummary = try #require(addedUnder)
        map.addBoundary(around: ["a"], newID: counter.next)
        let floating = map.addFloating(at: CGPoint(x: 900, y: 900), newID: counter.next)
        let addedUnderFloating = map.addChild(of: floating, newID: counter.next)
        let underFloating = try #require(addedUnderFloating)
        let layout = MapLayout.make(map, outlineWidth: 500) { _ in CGSize(width: 80, height: 30) }
        #expect(layout.order == ["c", "a", "b", "b1", summary, underSummary, "d", floating, underFloating])
        #expect(layout.frames[summary] == CGRect(x: 22, y: 144, width: 80, height: 30))
        #expect(layout.frames[underSummary] == CGRect(x: 44, y: 180, width: 80, height: 30))
        #expect(layout.frames["d"] == CGRect(x: 22, y: 216, width: 80, height: 30))
        #expect(layout.frames[floating] == CGRect(x: 0, y: 252, width: 80, height: 30))
        #expect(layout.frames[underFloating] == CGRect(x: 22, y: 288, width: 80, height: 30))
        #expect(layout.rule == 249)
        #expect(layout.boundaries.isEmpty && layout.braces.isEmpty && layout.lines.isEmpty)
        #expect(layout.toggles[floating] == CGPoint(x: -13, y: 267))
    }

    // MARK: Fold dots

    @Test func aFoldedOrgChartInAColumnKeepsItsDotOffTheNextSibling() throws {
        let map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c", "structure": "org", "folded": true"#,
            #""id": "a1", "parent": "a""#, #""id": "b", "parent": "c""#,
        ]))
        let layout = layOut(map)
        let a = try #require(layout.frames["a"]), b = try #require(layout.frames["b"])
        let dot = try #require(layout.toggles["a"])
        #expect(dot == CGPoint(x: a.midX, y: a.maxY + 13))
        #expect(b.minY >= a.maxY + 20 + 18)
        try Self.expectDotClear("a", in: layout, of: map)
    }

    @Test func aDotInAnOrgRowKeepsOffTheNextSibling() throws {
        let folded = try read(mapJSON([
            #""id": "c", "structure": "org""#, #""id": "a", "parent": "c", "structure": "right", "folded": true"#,
            #""id": "a1", "parent": "a""#, #""id": "b", "parent": "c""#,
        ]))
        let layout = layOut(folded)
        let a = try #require(layout.frames["a"]), b = try #require(layout.frames["b"])
        #expect(b.minX >= a.maxX + 20 + 16)
        try Self.expectDotClear("a", in: layout, of: folded)

        // A list whose children are narrower than it.
        let list = try read(mapJSON([
            #""id": "c", "structure": "org""#, #""id": "a", "parent": "c", "structure": "tree""#,
            #""id": "a1", "parent": "a""#, #""id": "b", "parent": "c""#,
        ]))
        let listed = MapLayout.make(list) { id in CGSize(width: id == "a1" ? 20 : 80, height: 30) }
        let la = try #require(listed.frames["a"]), lb = try #require(listed.frames["b"])
        #expect(lb.minX >= la.maxX + 20 + 16)
        try Self.expectDotClear("a", in: listed, of: list)
    }

    @Test func aFoldedTopicKeepsItsDotOffASummarysBracket() throws {
        let counter = Counter()
        var map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c", "folded": true"#,
            #""id": "a1", "parent": "a""#, #""id": "b", "parent": "c""#,
        ]))
        let added = map.addSummary(of: ["a", "b"], newID: counter.next)
        let s = try #require(added)
        let layout = layOut(map)
        let a = try #require(layout.frames["a"]), brace = try #require(layout.braces[s])
        #expect(brace.from.x >= a.maxX + 20)
        try Self.expectDotClear("a", in: layout, of: map)
    }

    @Test func aFoldedTopicKeepsItsDotOffABoundarysEdge() throws {
        let counter = Counter()
        var map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c", "folded": true"#,
            #""id": "a1", "parent": "a""#, #""id": "b", "parent": "c""#,
        ]))
        let added = map.addBoundary(around: ["a"], newID: counter.next)
        let id = try #require(added)
        let layout = layOut(map)
        let a = try #require(layout.frames["a"]), frame = try #require(layout.boundaries[id])
        #expect(frame.maxX == a.maxX + 20 + 10)
        try Self.expectDotClear("a", in: layout, of: map)
    }

    // MARK: Groups

    @Test func aBoundaryFramesItsRunAndMakesRoomForItself() throws {
        let counter = Counter()
        var map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
            #""id": "d", "parent": "c""#,
        ]))
        let added = map.addBoundary(around: ["a", "b"], newID: counter.next)
        let id = try #require(added)
        let layout = layOut(map)
        let a = try #require(layout.frames["a"]), b = try #require(layout.frames["b"]), d = try #require(layout.frames["d"])
        let frame = try #require(layout.boundaries[id])
        #expect(frame == a.union(b).insetBy(dx: -10, dy: -10))
        #expect(a.minX == 106 && d.minX == 96)
        #expect(d.minY == frame.maxY + 18)
        #expect(b.minY == a.maxY + 18)
        // Inside the boundary `a` stands 10 further off than `d`: its line
        // turns at the column's edge, 10 short of its end, and runs level.
        let toA = try #require(layout.lines.first { $0.topic == "a" })
        #expect(toA.kind == .curve)
        #expect(toA.points == [CGPoint(x: 40, y: 0), CGPoint(x: 96, y: a.midY), CGPoint(x: 106, y: a.midY)])
        let toD = try #require(layout.lines.first { $0.topic == "d" })
        #expect(toD.points[1] == toD.points[2])
        try Self.expectClear(toA, of: ["b", "d"], in: layout)

        map.setTitle(id, MindMapDocument.inline("Group"))
        let titled = layOut(map)
        let ta = try #require(titled.frames["a"]), tb = try #require(titled.frames["b"])
        let titledFrame = try #require(titled.boundaries[id])
        #expect(titledFrame.minY == ta.minY - 28 && titledFrame.maxY == tb.maxY + 10)
        #expect(titledFrame.minX == ta.minX - 10 && titledFrame.maxX == ta.maxX + 10)
    }

    @Test func aSummarysTopicStandsBeyondItsBracketAtTheMiddleOfItsRun() throws {
        let counter = Counter()
        var map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
            #""id": "d", "parent": "c""#,
        ]))
        let added = map.addSummary(of: ["a", "b"], newID: counter.next)
        let s = try #require(added)
        let layout = layOut(map)
        let a = try #require(layout.frames["a"]), b = try #require(layout.frames["b"])
        let d = try #require(layout.frames["d"]), topic = try #require(layout.frames[s])
        let brace = try #require(layout.braces[s])
        #expect(brace.growth == .right)
        #expect(brace.from == CGPoint(x: 176, y: a.minY) && brace.to == CGPoint(x: 176, y: b.maxY))
        let beyond: CGFloat = 176 + 14 + 10
        #expect(topic.minX == beyond)
        #expect(near(topic.midY, (a.minY + b.maxY) / 2))
        #expect(d.minY == b.maxY + 18)
        #expect(!layout.lines.contains { $0.topic == s })
        #expect(layout.order == ["c", "a", "b", s, "d"])

        // In an org chart the bracket is below the run.
        map.update([map.rootID]) { $0.structure = .org }
        let org = layOut(map)
        let oa = try #require(org.frames["a"]), ob = try #require(org.frames["b"]), os = try #require(org.frames[s])
        let orgBrace = try #require(org.braces[s])
        #expect(orgBrace.growth == .down)
        #expect(orgBrace.from == CGPoint(x: oa.minX, y: oa.maxY) && orgBrace.to == CGPoint(x: ob.maxX, y: ob.maxY))
        #expect(os.minY == oa.maxY + 24)
        #expect(near(os.midX, (oa.minX + ob.maxX) / 2))
    }

    @Test func aBoundaryInsideABoundaryNests() throws {
        let counter = Counter()
        var map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
            #""id": "d", "parent": "c""#,
        ]))
        let addedOuter = map.addBoundary(around: ["a", "b", "d"], newID: counter.next)
        let addedInner = map.addBoundary(around: ["a", "b"], newID: counter.next)
        let outer = try #require(addedOuter), inner = try #require(addedInner)
        let layout = layOut(map)
        let outerFrame = try #require(layout.boundaries[outer]), innerFrame = try #require(layout.boundaries[inner])
        let a = try #require(layout.frames["a"]), d = try #require(layout.frames["d"])
        #expect(innerFrame == a.union(layout.frames["b"] ?? .null).insetBy(dx: -10, dy: -10))
        #expect(outerFrame.minX == innerFrame.minX - 10 && outerFrame.minY == innerFrame.minY - 10)
        #expect(outerFrame.maxY == d.maxY + 10)
        #expect(a.minX == 96 + 20 && d.minX == 96 + 10)
    }

    // MARK: What shows

    @Test func showingABranchOnlyLeavesOutTheRestAndFloatingTopics() throws {
        let counter = Counter()
        var map = try read(mapJSON([
            #""id": "c""#, #""id": "a", "parent": "c", "side": "right""#, #""id": "a1", "parent": "a""#,
            #""id": "a2", "parent": "a""#, #""id": "b", "parent": "c", "side": "left""#,
        ]))
        let floating = map.addFloating(at: CGPoint(x: 400, y: 400), newID: counter.next)
        let whole = layOut(map)
        #expect(whole.frames[floating] != nil)
        let branch = layOut(map, root: "a")
        #expect(Set(branch.frames.keys) == ["a", "a1", "a2"])
        #expect(branch.order == ["a", "a1", "a2"])
        let a = try #require(branch.frames["a"])
        #expect(near(a.midX, 0) && near(a.midY, 0))
        // Shown alone, it is laid out from its own middle, 40 to its children.
        #expect(branch.frames["a1"]?.minX == a.maxX + 40)
        let bounds = try #require(branch.bounds)
        #expect(bounds.contains(a))
        #expect(layOut(map, root: "ghost").bounds == nil)
    }

    @Test func aFloatingTopicIsWhereItSays() throws {
        let counter = Counter()
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#]))
        let floating = map.addFloating(at: CGPoint(x: 300, y: -200), newID: counter.next)
        let added = map.addChild(of: floating, newID: counter.next)
        let child = try #require(added)
        let layout = layOut(map)
        #expect(layout.frames[floating] == CGRect(x: 300, y: -200, width: 80, height: 30))
        #expect(layout.frames[child] == CGRect(x: 420, y: -200, width: 80, height: 30))
        #expect(layout.order == ["c", "a", floating, child])
        #expect(layout.growth[floating] == .right)
        let bounds = try #require(layout.bounds)
        #expect(bounds.contains(CGRect(x: 300, y: -200, width: 200, height: 30)))
    }

    // MARK: Any map

    @Test func noTwoTopicsOverlapAndSiblingsKeepTheirOrder() throws {
        for seed in UInt64(1)...200 {
            var random = SplitMix64(state: seed)
            let map = Self.randomMap(&random)
            var sizes: [String: CGSize] = [:]
            for id in map.allTopics.sorted() {
                sizes[id] = CGSize(width: CGFloat(Int.random(in: 2...720, using: &random)) / 2,
                                   height: CGFloat(Int.random(in: 2...800, using: &random)) / 2)
            }
            var asked: [String: Int] = [:]
            let layout = MapLayout.make(map) { id in
                asked[id, default: 0] += 1
                return sizes[id] ?? .zero
            }
            Self.check(layout, of: map, sizes: sizes, asked: asked, seed: seed)
            Self.checkOutline(of: map, sizes: sizes, seed: seed)

            // The same map with a timeline or a fishbone at the centre, so
            // that both are drawn at the root as often as in branches.
            var lined = map
            lined.update([map.rootID]) { $0.structure = seed.isMultiple(of: 2) ? .timeline : .fishbone }
            var linedAsked: [String: Int] = [:]
            let linedLayout = MapLayout.make(lined) { id in
                linedAsked[id, default: 0] += 1
                return sizes[id] ?? .zero
            }
            Self.check(linedLayout, of: lined, sizes: sizes, asked: linedAsked, seed: seed)
        }
    }

    @Test func aMapOfTwoThousandTopicsAHundredDeepIsLaidOut() throws {
        // A chain 99 below the centre, and the rest hung along it.
        var topics = [#""id": "c""#]
        for depth in 1..<100 { topics.append(#""id": "t\#(depth)", "parent": "\#(depth == 1 ? "c" : "t\(depth - 1)")""#) }
        for at in 100..<2000 { topics.append(#""id": "t\#(at)", "parent": "t\#(at % 99 + 1)""#) }
        let map = try read(mapJSON(topics))
        #expect(map.topics.count == 2000)
        var asked = 0
        let started = ContinuousClock.now
        let layout = MapLayout.make(map) { _ in
            asked += 1
            return CGSize(width: 80, height: 30)
        }
        let took = ContinuousClock.now - started
        #expect(layout.frames.count == 2000 && layout.order.count == 2000)
        #expect(asked == 2000)
        #expect(layout.frames["t99"] != nil)
        #expect(took < .seconds(5), "took \(took)")
    }

    // MARK: Helpers

    /// Whether the segment from one point to another passes through the
    /// inside of a rect, clipped as Liang and Barsky do.
    private static func crosses(_ from: CGPoint, _ to: CGPoint, _ rect: CGRect) -> Bool {
        let inside = rect.insetBy(dx: 0.001, dy: 0.001)
        guard !inside.isNull, !inside.isEmpty else { return false }
        let dx = to.x - from.x, dy = to.y - from.y
        var low: CGFloat = 0, high: CGFloat = 1
        for (p, q) in [(-dx, from.x - inside.minX), (dx, inside.maxX - from.x),
                       (-dy, from.y - inside.minY), (dy, inside.maxY - from.y)] {
            if p == 0 {
                if q < 0 { return false }
            } else {
                let t = q / p
                if p < 0 { low = max(low, t) } else { high = min(high, t) }
                if low > high { return false }
            }
        }
        return true
    }

    /// A point within half a point of a rect's edge.
    private static func onEdge(_ point: CGPoint, of rect: CGRect) -> Bool {
        rect.insetBy(dx: -0.5, dy: -0.5).contains(point) && !rect.insetBy(dx: 0.5, dy: 0.5).contains(point)
    }

    private static func strictlyOverlap(_ one: CGRect, _ other: CGRect) -> Bool {
        let shared = one.intersection(other)
        return !shared.isNull && shared.width > 0.001 && shared.height > 0.001
    }

    /// The topic at the root of the tree a topic is in: the centre or a
    /// floating topic. Floating trees may lie over anything, so a dot is
    /// held clear only of what is in its own tree.
    private static func tree(of id: String, in map: MindMapDocument) -> String {
        map.ancestors(of: id).last ?? id
    }

    /// What a topic's fold dot touches that it must not: a showing topic's
    /// frame, its own too; a boundary's edge, within half its padding either
    /// side; a summary's bracket; another dot.
    private static func dotProblems(_ id: String, in layout: MapLayout, of map: MindMapDocument) -> [String] {
        guard let middle = layout.toggles[id] else { return ["\(id) has no dot"] }
        let radius = MapMetrics.standard.foldDotRadius
        let dot = CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius)
        let root = tree(of: id, in: map)
        var problems: [String] = []
        for (other, frame) in layout.frames where tree(of: other, in: map) == root && strictlyOverlap(dot, frame) {
            problems.append("the dot of \(id) is on \(other)")
        }
        let band = MapMetrics.standard.boundaryPadding / 2
        for boundary in map.boundaries {
            guard let frame = layout.boundaries[boundary.id], let first = boundary.topics.first,
                tree(of: first, in: map) == root
            else { continue }
            let meets = strictlyOverlap(dot, frame.insetBy(dx: -band, dy: -band))
            if meets && !frame.insetBy(dx: band, dy: band).contains(dot) {
                problems.append("the dot of \(id) is on the edge of \(boundary.id)")
            }
        }
        let width = MapMetrics.standard.bracketWidth
        for (summary, brace) in layout.braces where tree(of: summary, in: map) == root {
            var box = CGRect(x: min(brace.from.x, brace.to.x), y: min(brace.from.y, brace.to.y),
                             width: abs(brace.to.x - brace.from.x), height: abs(brace.to.y - brace.from.y))
            switch brace.growth {
            case .right: box.size.width = width
            case .left: box.origin.x -= width; box.size.width = width
            case .down: box.size.height = width
            case .up: box.origin.y -= width; box.size.height = width
            }
            if strictlyOverlap(dot, box) { problems.append("the dot of \(id) is on the bracket of \(summary)") }
        }
        for (other, point) in layout.toggles where other != id && tree(of: other, in: map) == root {
            if hypot(point.x - middle.x, point.y - middle.y) < 2 * radius - 0.001 {
                problems.append("the dot of \(id) is on the dot of \(other)")
            }
        }
        return problems
    }

    private static func expectDotClear(_ id: String, in layout: MapLayout, of map: MindMapDocument) throws {
        let problems = dotProblems(id, in: layout, of: map)
        #expect(problems.isEmpty, "\(problems)")
    }

    /// No point of a line's segments lies inside any of these topics' frames.
    private static func expectClear(_ line: MapLine, of ids: [String], in layout: MapLayout) throws {
        for id in ids {
            let frame = try #require(layout.frames[id])
            let path = line.path()
            for (from, to) in zip(path, path.dropFirst()) {
                for step in 0...100 {
                    let t = CGFloat(step) / 100
                    let point = CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
                    #expect(!frame.insetBy(dx: 0.001, dy: 0.001).contains(point), "the line to \(line.topic ?? "") crosses \(id)")
                }
            }
        }
    }

    /// What every layout of any map must be.
    private static func check(_ layout: MapLayout, of map: MindMapDocument, sizes: [String: CGSize],
                              asked: [String: Int], seed: UInt64) {
        let showing = map.allTopics.filter(map.isVisible)
        #expect(Set(layout.frames.keys) == Set(showing), "seed \(seed): what shows")
        #expect(layout.order.count == layout.frames.count && Set(layout.order) == Set(layout.frames.keys),
                "seed \(seed): the order")
        #expect(asked.count == showing.count && asked.values.allSatisfy { $0 == 1 }, "seed \(seed): size asked once")

        for (id, frame) in layout.frames {
            #expect(frame.size == sizes[id], "seed \(seed): \(id) is not its size")
        }
        for line in layout.lines {
            #expect(line.from.map { layout.frames[$0] != nil } ?? false, "seed \(seed): a line leaves a topic that shows")
            if let topic = line.topic { #expect(line.from == map.topics[topic]?.parent, "seed \(seed): from its parent") }
        }

        func finite(_ point: CGPoint) -> Bool { point.x.isFinite && point.y.isFinite }
        func finite(_ rect: CGRect) -> Bool { finite(rect.origin) && rect.width.isFinite && rect.height.isFinite }
        #expect(layout.frames.values.allSatisfy(finite), "seed \(seed): a frame is not finite")
        #expect(layout.boundaries.values.allSatisfy(finite), "seed \(seed): a boundary is not finite")
        #expect(layout.lines.allSatisfy { $0.points.allSatisfy(finite) }, "seed \(seed): a line is not finite")
        #expect(layout.braces.values.allSatisfy { finite($0.from) && finite($0.to) }, "seed \(seed): a brace")
        #expect(layout.toggles.values.allSatisfy(finite), "seed \(seed): a toggle is not finite")
        #expect(layout.toggles[map.rootID] == nil, "seed \(seed): the centre has a fold dot")
        for id in layout.toggles.keys {
            for problem in Self.dotProblems(id, in: layout, of: map) {
                Issue.record("seed \(seed): \(problem)")
            }
        }
        // A line that reaches no topic, a timeline's line or a fishbone's
        // spine, leaves its topic's edge and ends on the edge of one of its
        // children or at the foot of one of their bones. It crosses no frame
        // but those standing on it.
        var heads: [String] = []
        for line in layout.lines where line.topic == nil {
            guard let first = line.points.first, let last = line.points.last,
                let head = layout.order.first(where: { id in
                    layout.frames[id].map { Self.onEdge(first, of: $0) } == true && !map.children(of: id).isEmpty
                })
            else {
                Issue.record("seed \(seed): a line from nothing: \(line)")
                continue
            }
            heads.append(head)
            #expect(line.kind == .straight, "seed \(seed): the line of \(head) is not straight")
            let children = map.children(of: head)
            let reaches = children.contains { child in
                layout.frames[child].map { Self.onEdge(last, of: $0) } == true
                    || layout.lines.contains { $0.topic == child && $0.points.first.map { Self.touching($0, last) } == true }
            }
            #expect(reaches, "seed \(seed): the line of \(head) ends on nothing of its own")
            let root = Self.tree(of: head, in: map)
            for (other, frame) in layout.frames where Self.tree(of: other, in: map) == root {
                let standing = children.contains(other) && frame.minY < first.y && frame.maxY > first.y
                if standing { continue }
                #expect(!Self.crosses(first, last, frame), "seed \(seed): the line of \(head) crosses \(other)")
            }
        }

        for line in layout.lines {
            guard let topic = line.topic else { continue }
            guard let first = line.points.first, let last = line.points.last,
                let to = layout.frames[topic], let parent = map.topic(topic)?.parent, let from = layout.frames[parent]
            else {
                Issue.record("seed \(seed): a line to nothing: \(line)")
                continue
            }
            // A line leaves its parent's edge, or a bone leaves its
            // parent's spine, or a rib its parent's bone.
            let leaves = Self.onEdge(first, of: from) || layout.lines.contains { other in
                guard other.kind == .straight, other.topic == parent || (other.topic == nil && heads.contains(parent)),
                    let one = other.points.first, let two = other.points.last
                else { return false }
                if other.topic == nil && !Self.onEdge(one, of: from) { return false }
                return Self.distance(from: first, toSegment: one, two) < 0.5
            }
            #expect(leaves, "seed \(seed): the line to \(topic) leaves \(parent) off its edge")
            #expect(Self.onEdge(last, of: to), "seed \(seed): the line to \(topic) arrives off its edge")
            // It runs the way it leaves, so a branch never grows back
            // across the line to it.
            let onward: Bool
            switch line.growth {
            case .right: onward = last.x > first.x
            case .left: onward = last.x < first.x
            case .down: onward = last.y > first.y
            case .up: onward = last.y < first.y
            }
            #expect(onward, "seed \(seed): the line to \(topic) runs back toward \(parent)")
            // No line passes through any topic's frame, those it joins
            // included: it may only touch them at its ends.
            let root = Self.tree(of: topic, in: map)
            let path = line.path()
            for (other, frame) in layout.frames where Self.tree(of: other, in: map) == root {
                let crosses = zip(path, path.dropFirst()).contains { Self.crosses($0, $1, frame) }
                #expect(!crosses, "seed \(seed): the line to \(topic) crosses \(other)")
            }
        }

        let bounds = layout.bounds ?? .null
        #expect(finite(bounds), "seed \(seed): the bounds")
        for (id, frame) in layout.frames {
            #expect(bounds.insetBy(dx: -0.001, dy: -0.001).contains(frame), "seed \(seed): \(id) is out of bounds")
        }

        // The centre and everything under it: floating topics may lie anywhere.
        let attached = ([map.rootID] + map.descendants(of: map.rootID)).compactMap { id in
            layout.frames[id].map { (id, $0) }
        }
        for (at, (one, first)) in attached.enumerated() {
            for (other, second) in attached[(at + 1)...] {
                let overlap = first.intersection(second)
                #expect(overlap.isNull || overlap.width < 0.001 || overlap.height < 0.001,
                        "seed \(seed): \(one) \(first) overlaps \(other) \(second)")
            }
        }

        // Siblings in order along the way their parent stacks them.
        let sides = map.mainSides
        for parent in layout.frames.keys {
            let children = map.children(of: parent).filter { layout.frames[$0] != nil }
            let lanes = parent == map.rootID && !sides.isEmpty
                ? [children.filter { sides[$0] == .right }, children.filter { sides[$0] != .right }]
                : [children]
            // Not the way they grow: a list hung below a timeline's line
            // grows down and stacks a column.
            let row = layout.sequence[parent] == .right
            let alongALine = heads.contains(parent)
            let backward = layout.growth[parent] == .left
            for lane in lanes {
                for (before, after) in zip(lane, lane.dropFirst()) {
                    guard let one = layout.frames[before], let next = layout.frames[after] else { continue }
                    let inOrder: Bool
                    if alongALine {
                        // Along a timeline's line the frames, along a
                        // fishbone's spine the bones' feet.
                        let feet = [before, after].compactMap { id in layout.lines.first { $0.topic == id }?.points.first }
                        if feet.count == 2 {
                            inOrder = backward ? feet[0].x >= feet[1].x - 0.001 : feet[0].x <= feet[1].x + 0.001
                        } else {
                            inOrder = backward ? one.minX >= next.maxX - 0.001 : one.maxX <= next.minX + 0.001
                        }
                    } else {
                        inOrder = row ? one.maxX <= next.minX + 0.001 : one.maxY <= next.minY + 0.001
                    }
                    #expect(inOrder, "seed \(seed): \(before) and \(after) under \(parent) are out of order")
                }
            }
        }
    }

    private static func touching(_ one: CGPoint, _ other: CGPoint) -> Bool {
        abs(one.x - other.x) < 0.5 && abs(one.y - other.y) < 0.5
    }

    private static func distance(from point: CGPoint, toSegment one: CGPoint, _ two: CGPoint) -> CGFloat {
        let dx = two.x - one.x, dy = two.y - one.y
        let length = dx * dx + dy * dy
        let t = length == 0 ? 0 : max(0, min(1, ((point.x - one.x) * dx + (point.y - one.y) * dy) / length))
        return hypot(point.x - (one.x + t * dx), point.y - (one.y + t * dy))
    }

    /// What every outline of any map must be: a row to each topic that
    /// shows, depth first, each indented by its depth, 6 below the one
    /// before, a summary's topic after its run, floating topics under the
    /// rule.
    private static func checkOutline(of map: MindMapDocument, sizes: [String: CGSize], seed: UInt64) {
        var asked: [String: Int] = [:]
        let layout = MapLayout.make(map, outlineWidth: 640) { id in
            asked[id, default: 0] += 1
            return sizes[id] ?? .zero
        }
        let showing = map.allTopics.filter(map.isVisible)
        #expect(Set(layout.frames.keys) == Set(showing), "seed \(seed): what shows in the outline")
        #expect(asked.count == showing.count && asked.values.allSatisfy { $0 == 1 }, "seed \(seed): outline sizes")
        #expect(layout.order.count == showing.count, "seed \(seed): the outline's order")
        #expect(layout.lines.isEmpty && layout.boundaries.isEmpty && layout.braces.isEmpty, "seed \(seed): outline marks")
        var y: CGFloat = 0
        var depths: [String: Int] = [:]
        for (at, id) in layout.order.enumerated() {
            guard let frame = layout.frames[id] else { continue }
            let depth = map.depth(of: id)
            depths[id] = depth
            #expect(frame.origin == CGPoint(x: CGFloat(depth) * 22, y: y) && frame.size == sizes[id],
                    "seed \(seed): the row of \(id) is at \(frame)")
            #expect(layout.growth[id] == .down, "seed \(seed): outline growth")
            if at > 0 {
                let previous = layout.order[at - 1]
                let before = depths[previous] ?? 0
                #expect(depth <= before + 1, "seed \(seed): \(id) is too deep after \(previous)")
                if depth == before + 1 { #expect(map.topic(id)?.parent == previous, "seed \(seed): \(id) not under \(previous)") }
            }
            let hasToggle = !(map.childOrder[id] ?? []).isEmpty && id != map.rootID
            #expect(layout.toggles[id] == (hasToggle ? CGPoint(x: frame.minX - 13, y: frame.midY) : nil),
                    "seed \(seed): the outline's dot of \(id)")
            y = frame.maxY + 6
        }
        let index = Dictionary(uniqueKeysWithValues: layout.order.enumerated().map { ($1, $0) })
        for id in layout.order {
            guard let names = map.topic(id)?.summary, let at = index[id] else { continue }
            for name in names {
                for member in [name] + map.descendants(of: name) {
                    if let place = index[member] { #expect(place < at, "seed \(seed): \(id) is before \(member)") }
                }
            }
        }
        let firstFloating = map.floating.compactMap { layout.frames[$0] }.first
        if let firstFloating {
            let attached = ([map.rootID] + map.descendants(of: map.rootID)).compactMap { layout.frames[$0] }
            let last = attached.map(\.maxY).max() ?? 0
            #expect(layout.rule == (last + firstFloating.minY) / 2, "seed \(seed): the rule")
        } else {
            #expect(layout.rule == nil, "seed \(seed): a rule with nothing floating")
        }
    }

    /// A map made at random by the edits a person makes: every shape,
    /// sides, floating topics, boundaries with and without titles,
    /// summaries with topics under them, and folds.
    private static func randomMap(_ random: inout SplitMix64) -> MindMapDocument {
        let counter = Counter()
        var map = MindMapDocument(newID: counter.next)
        let shapes: [MapStructure?] = [nil, nil] + MapStructure.allCases
        map.update([map.rootID]) { $0.structure = MapStructure.allCases.randomElement(using: &random) }
        for _ in 0..<Int.random(in: 1...50, using: &random) {
            let all = map.allTopics
            if Int.random(in: 0..<12, using: &random) == 0 {
                map.addFloating(at: CGPoint(x: Int.random(in: -500...500, using: &random),
                                            y: Int.random(in: -500...500, using: &random)), newID: counter.next)
                continue
            }
            let parent = all.randomElement(using: &random) ?? map.rootID
            let side = [MapSide.left, .right, nil].randomElement(using: &random) ?? nil
            map.addChild(of: parent, side: side, newID: counter.next)
        }
        for id in map.allTopics where Int.random(in: 0..<4, using: &random) == 0 {
            let shape = shapes.randomElement(using: &random) ?? nil
            map.update([id]) { $0.structure = shape }
        }
        for _ in 0..<Int.random(in: 0...6, using: &random) {
            guard let pick = map.allTopics.randomElement(using: &random) else { continue }
            let run = map.run(of: pick)
            let start = run.firstIndex(of: pick) ?? 0
            let end = min(run.count - 1, start + Int.random(in: 0...2, using: &random))
            let ids = Set(run[start...end])
            if Bool.random(using: &random) {
                if let id = map.addBoundary(around: ids, newID: counter.next), Bool.random(using: &random) {
                    map.setTitle(id, MindMapDocument.inline("Title"))
                }
            } else if let id = map.addSummary(of: ids, newID: counter.next), Bool.random(using: &random) {
                map.addChild(of: id, newID: counter.next)
            }
        }
        let folds = Set(map.allTopics.filter { _ in Int.random(in: 0..<8, using: &random) == 0 })
        map.setFolded(folds, true)
        return map
    }
}
