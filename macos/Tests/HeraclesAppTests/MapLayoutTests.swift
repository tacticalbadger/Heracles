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
        #expect(line.points == [CGPoint(x: 176, y: 0), CGPoint(x: 216, y: -40)])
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
        #expect(layout.toggles["c"] == CGPoint(x: 0, y: 28))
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
        #expect(Set(layout.toggles.keys) == ["c", "a"])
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

        func finite(_ point: CGPoint) -> Bool { point.x.isFinite && point.y.isFinite }
        func finite(_ rect: CGRect) -> Bool { finite(rect.origin) && rect.width.isFinite && rect.height.isFinite }
        #expect(layout.frames.values.allSatisfy(finite), "seed \(seed): a frame is not finite")
        #expect(layout.boundaries.values.allSatisfy(finite), "seed \(seed): a boundary is not finite")
        #expect(layout.lines.allSatisfy { $0.points.allSatisfy(finite) }, "seed \(seed): a line is not finite")
        #expect(layout.braces.values.allSatisfy { finite($0.from) && finite($0.to) }, "seed \(seed): a brace")
        #expect(layout.toggles.values.allSatisfy(finite), "seed \(seed): a toggle is not finite")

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
            let row = layout.growth[parent] == .down
            for lane in lanes {
                for (before, after) in zip(lane, lane.dropFirst()) {
                    guard let one = layout.frames[before], let next = layout.frames[after] else { continue }
                    let inOrder = row ? one.maxX <= next.minX + 0.001 : one.maxY <= next.minY + 0.001
                    #expect(inOrder, "seed \(seed): \(before) and \(after) under \(parent) are out of order")
                }
            }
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
