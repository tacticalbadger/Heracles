import CoreGraphics
import Foundation
import Testing

@testable import HeraclesApp

/// A document of topics, each given as its attributes.
private func mapJSON(_ topics: [String]) -> String {
    let nodes = topics.map { #"{"type": "mindTopic", "attrs": {\#($0)}}"# }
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

/// Every topic 80 by 30.
private func layOut(_ map: MindMapDocument) -> MapLayout {
    MapLayout.make(map) { _ in CGSize(width: 80, height: 30) }
}

private let topicSize = CGSize(width: 80, height: 30)

private func middle(_ rect: CGRect) -> CGPoint {
    CGPoint(x: rect.midX, y: rect.midY)
}

/// A centre growing right with three main topics: `c` at (-40, -15), and
/// `a`, `b`, `d` at x 96 and y -63, -15 and 33.
private func threeMain() throws -> MindMapDocument {
    try read(mapJSON([
        #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
        #""id": "d", "parent": "c""#,
    ]))
}

struct MapGeometryTests {
    // MARK: The pointer

    @Test func thePointerFindsATopicAToggleABoundarysEdgeAndARelationship() throws {
        let counter = Counter()
        var map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
            #""id": "b", "parent": "c""#, #""id": "d", "parent": "c""#,
        ]))
        let addedBoundary = map.addBoundary(around: ["b", "d"], newID: counter.next)
        let addedRelation = map.addRelation(from: "a1", to: "d", newID: counter.next)
        let boundary = try #require(addedBoundary), relation = try #require(addedRelation)
        let floating = map.addFloating(at: CGPoint(x: -60, y: -20), newID: counter.next)
        let layout = layOut(map)
        let c = try #require(layout.frames["c"]), a = try #require(layout.frames["a"])

        #expect(layout.topic(at: middle(a)) == "a")
        #expect(layout.topic(at: CGPoint(x: 2000, y: 2000)) == nil)
        // A floating topic lies over the centre and wins where it does.
        let float = try #require(layout.frames[floating])
        #expect(float.intersects(c))
        let shared = float.intersection(c)
        #expect(layout.topic(at: middle(shared)) == floating)

        let dot = try #require(layout.toggles["a"])
        #expect(layout.toggle(at: CGPoint(x: dot.x + 3, y: dot.y - 2), within: 8) == "a")
        #expect(layout.toggle(at: CGPoint(x: dot.x + 30, y: dot.y), within: 8) == nil)

        let frame = try #require(layout.boundaries[boundary])
        #expect(layout.boundary(at: CGPoint(x: frame.maxX + 2, y: frame.midY), within: 4) == boundary)
        #expect(layout.boundary(at: CGPoint(x: frame.midX, y: frame.minY + 3), within: 4) == boundary)
        #expect(layout.boundary(at: CGPoint(x: frame.midX, y: frame.minY - 10), within: 4) == nil)
        // Well inside, the point is on a topic or on nothing, not the
        // boundary.
        let b = try #require(layout.frames["b"])
        #expect(layout.boundary(at: middle(b), within: 4) == nil)
        // A titled boundary takes a click in the strip at its top.
        map.setTitle(boundary, MindMapDocument.inline("Group"))
        let titled = layOut(map)
        let titledFrame = try #require(titled.boundaries[boundary])
        #expect(titled.boundary(at: CGPoint(x: titledFrame.midX, y: titledFrame.minY + 14), within: 4) == boundary)
        #expect(layout.boundary(at: CGPoint(x: frame.midX, y: frame.minY + 14), within: 4) == nil)

        let curve = MapCurve.relation(from: try #require(layout.frames["a1"]), to: try #require(layout.frames["d"]))
        #expect(map.relation(at: curve.middle, in: layout, within: 4) == relation)
        #expect(map.relation(at: CGPoint(x: curve.middle.x + 40, y: curve.middle.y + 200), in: layout, within: 4) == nil)
        // Folded out of sight, an end does not show and nor does the
        // relationship.
        var folded = map
        folded.setFolded(["a"], true)
        #expect(folded.relation(at: curve.middle, in: layOut(folded), within: 400) == nil)

        let box = CGRect(x: 90, y: -70, width: 20, height: 60)
        #expect(layout.topics(in: box) == ["a", "b"])
    }

    @Test func anArrowKeyGoesToTheNearestTopicThatWay() throws {
        let map = try read(mapJSON([
            #""id": "c""#, #""id": "r", "parent": "c", "side": "right""#, #""id": "r1", "parent": "r""#,
            #""id": "r2", "parent": "r""#, #""id": "r3", "parent": "r""#, #""id": "s", "parent": "c", "side": "right""#,
            #""id": "l", "parent": "c", "side": "left""#,
        ]))
        let layout = layOut(map)
        #expect(layout.nearest(from: "c", toward: .right) == "r")
        #expect(layout.nearest(from: "c", toward: .left) == "l")
        #expect(layout.nearest(from: "r", toward: .down) == "s")
        // Straight above beats nearer but further across.
        #expect(layout.nearest(from: "s", toward: .up) == "r")
        #expect(layout.nearest(from: "r", toward: .right) == "r2")
        #expect(layout.nearest(from: "l", toward: .left) == nil)
        #expect(layout.nearest(from: "ghost", toward: .left) == nil)
    }

    // MARK: Drops

    @Test func aDropOntoATopicIsItsLastChild() throws {
        let map = try threeMain()
        let layout = layOut(map)
        let a = try #require(layout.frames["a"])
        let drop = map.drop(of: ["d"], at: middle(a), in: layout, reach: 20, size: topicSize)
        #expect(drop == MapDrop(place: .child(of: "a", at: nil, side: nil), mark: .onto("a")))
        // Something new, a note or a picture, is dropped the same way.
        let new = map.drop(of: [], at: middle(a), in: layout, reach: 20, size: topicSize)
        #expect(new?.place == .child(of: "a", at: nil, side: nil))
        // What it gives, `move` takes.
        var moved = map
        let place = try #require(drop).place
        let didMove = moved.move(["d"], to: place)
        #expect(didMove)
        #expect(moved.children(of: "a") == ["d"])
    }

    @Test func aDropNearAGapIsThatPlace() throws {
        let map = try threeMain()
        let layout = layOut(map)
        // Before the first: 5 above `a`, a line where the new topic's left
        // edge would be.
        let first = map.drop(of: [], at: CGPoint(x: 130, y: -70), in: layout, reach: 20, size: topicSize)
        #expect(first == MapDrop(place: .child(of: "c", at: 0, side: nil),
                                 mark: .gap(CGPoint(x: 96, y: -68), CGPoint(x: 176, y: -68))))
        // Between `a` and `b`.
        let between = map.drop(of: [], at: CGPoint(x: 150, y: -24), in: layout, reach: 20, size: topicSize)
        #expect(between == MapDrop(place: .child(of: "c", at: 1, side: nil),
                                   mark: .gap(CGPoint(x: 96, y: -24), CGPoint(x: 176, y: -24))))
        // After the last.
        let last = map.drop(of: [], at: CGPoint(x: 120, y: 75), in: layout, reach: 20, size: topicSize)
        #expect(last == MapDrop(place: .child(of: "c", at: 3, side: nil),
                                mark: .gap(CGPoint(x: 96, y: 68), CGPoint(x: 176, y: 68))))

        // On a map with two sides a gap on the left is on the left, its `at`
        // counted among all the centre's children.
        let sides = try read(mapJSON([
            #""id": "c""#, #""id": "r1", "parent": "c", "side": "right""#, #""id": "l1", "parent": "c", "side": "left""#,
            #""id": "l2", "parent": "c", "side": "left""#, #""id": "r2", "parent": "c", "side": "right""#,
        ]))
        let twoSided = layOut(sides)
        let l1 = try #require(twoSided.frames["l1"]), l2 = try #require(twoSided.frames["l2"])
        let gapY = (l1.maxY + l2.minY) / 2
        let left = sides.drop(of: [], at: CGPoint(x: -130, y: gapY), in: twoSided, reach: 20, size: topicSize)
        #expect(left == MapDrop(place: .child(of: "c", at: 2, side: .left),
                                mark: .gap(CGPoint(x: l1.maxX, y: gapY), CGPoint(x: l1.maxX - 80, y: gapY))))
        // After the last on the left: just after it in the whole list.
        let afterLeft = sides.drop(of: [], at: CGPoint(x: -130, y: l2.maxY + 5), in: twoSided, reach: 20, size: topicSize)
        #expect(afterLeft?.place == .child(of: "c", at: 3, side: .left))
        // A side with no topics takes one at the end.
        let oneSided = try read(mapJSON([#""id": "c""#, #""id": "r1", "parent": "c", "side": "right""#]))
        let lone = layOut(oneSided)
        let empty = oneSided.drop(of: [], at: CGPoint(x: -110, y: 0), in: lone, reach: 20, size: topicSize)
        #expect(empty?.place == .child(of: "c", at: nil, side: .left))
    }

    @Test func aDropFarFromEverythingFloats() throws {
        let map = try threeMain()
        let layout = layOut(map)
        let far = CGPoint(x: 1000, y: 1000)
        let drop = map.drop(of: ["b"], at: far, in: layout, reach: 20, size: topicSize)
        #expect(drop == MapDrop(place: .floating(CGPoint(x: 960, y: 985)),
                                mark: .float(CGRect(x: 960, y: 985, width: 80, height: 30))))
        #expect(map.drop(of: ["b"], at: far, in: layout, reach: 20, size: topicSize, floats: false) == nil)
    }

    @Test func aBranchOverItselfOrAnythingUnderItHasNoDrop() throws {
        let map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
            #""id": "a11", "parent": "a1""#, #""id": "a111", "parent": "a11""#, #""id": "b", "parent": "c""#,
        ]))
        let layout = layOut(map)
        for id in ["a", "a1", "a11", "a111"] {
            let frame = try #require(layout.frames[id])
            #expect(map.drop(of: ["a"], at: middle(frame), in: layout, reach: 200, size: topicSize) == nil, "\(id)")
        }
        // Something new has nothing dragged, and goes onto it.
        let deep = try #require(layout.frames["a111"])
        #expect(map.drop(of: [], at: middle(deep), in: layout, reach: 20, size: topicSize)?.mark == .onto("a111"))
    }

    @Test func aBranchIsNotDroppedInsideItself() throws {
        let map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
            #""id": "a2", "parent": "a""#, #""id": "b", "parent": "c""#,
        ]))
        let layout = layOut(map)
        let a1 = try #require(layout.frames["a1"]), a2 = try #require(layout.frames["a2"])
        let a = try #require(layout.frames["a"])
        // Over its own child, between its children, and over itself: never
        // under itself, and nothing at all when it may not float.
        for point in [middle(a1), CGPoint(x: a1.midX, y: (a1.maxY + a2.minY) / 2), middle(a)] {
            let drop = map.drop(of: ["a"], at: point, in: layout, reach: 6, size: topicSize, floats: false)
            if case let .child(parent, _, _) = drop?.place {
                #expect(parent != "a" && parent != "a1" && parent != "a2", "\(point)")
            }
            let floating = map.drop(of: ["a"], at: point, in: layout, reach: 6, size: topicSize)
            if case let .child(parent, _, _) = floating?.place {
                #expect(!["a", "a1", "a2"].contains(parent), "\(point)")
            }
        }
        #expect(map.drop(of: ["a"], at: middle(a1), in: layout, reach: 6, size: topicSize, floats: false) == nil)
        // Over itself it lands nowhere; just beside, in the gap it already
        // sits in.
        #expect(map.drop(of: ["a"], at: middle(a), in: layout, reach: 20, size: topicSize) == nil)
        let home = map.drop(of: ["a"], at: CGPoint(x: a.minX - 3, y: a.midY), in: layout, reach: 20, size: topicSize)
        #expect(home?.place == .child(of: "c", at: 0, side: nil))
    }

    @Test func theCentreIsNotDropped() throws {
        let map = try threeMain()
        let layout = layOut(map)
        let b = try #require(layout.frames["b"])
        #expect(map.drop(of: ["c"], at: middle(b), in: layout, reach: 20, size: topicSize) == nil)
        #expect(map.drop(of: ["c"], at: CGPoint(x: 900, y: 900), in: layout, reach: 20, size: topicSize) == nil)
        #expect(map.drop(of: ["ghost"], at: middle(b), in: layout, reach: 20, size: topicSize) == nil)
    }

    @Test func aGapCountsWithoutWhatIsDragged() throws {
        let map = try threeMain()
        let layout = layOut(map)
        let d = try #require(layout.frames["d"])
        let drop = map.drop(of: ["b"], at: CGPoint(x: 120, y: d.maxY + 6), in: layout, reach: 20, size: topicSize)
        #expect(drop?.place == .child(of: "c", at: 2, side: nil))
        var moved = map
        let place = try #require(drop).place
        let didMove = moved.move(["b"], to: place)
        #expect(didMove)
        #expect(moved.children(of: "c") == ["a", "d", "b"])
        // Dropped in the gap it sits in, beside itself, it stays.
        let b = try #require(layout.frames["b"])
        let home = map.drop(of: ["b"], at: CGPoint(x: b.minX - 3, y: b.midY), in: layout, reach: 20, size: topicSize)
        #expect(home?.place == .child(of: "c", at: 1, side: nil))
    }

    @Test func aDropInTheOutlineIsOntoARowOrInTheGapAtThePointer() throws {
        let map = try read(mapJSON([
            #""id": "c""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#, #""id": "b", "parent": "c""#,
        ]))
        let layout = MapLayout.make(map, outlineWidth: 400) { _ in topicSize }
        // Rows: c at y 0, a at 36 (x 22), a1 at 72 (x 44), b at 108 (x 22).
        let onto = map.drop(of: ["b"], at: CGPoint(x: 300, y: 50), in: layout, reach: 20, size: topicSize, floats: false)
        #expect(onto == MapDrop(place: .child(of: "a", at: nil, side: nil), mark: .onto("a")))
        // Between a1 and b, far to the right of a1's edge: a1's first child.
        let deeper = map.drop(of: [], at: CGPoint(x: 100, y: 105), in: layout, reach: 20, size: topicSize, floats: false)
        #expect(deeper == MapDrop(place: .child(of: "a1", at: 0, side: nil),
                                  mark: .gap(CGPoint(x: 66, y: 105), CGPoint(x: 400, y: 105))))
        // Near a1's edge: its next sibling.
        let sibling = map.drop(of: [], at: CGPoint(x: 50, y: 105), in: layout, reach: 20, size: topicSize, floats: false)
        #expect(sibling?.place == .child(of: "a", at: 1, side: nil))
        // Left of a1's edge, a1 being the last child: after its parent, on
        // its side of the map.
        let out = map.drop(of: [], at: CGPoint(x: 30, y: 105), in: layout, reach: 20, size: topicSize, floats: false)
        #expect(out == MapDrop(place: .child(of: "c", at: 1, side: .right),
                               mark: .gap(CGPoint(x: 22, y: 105), CGPoint(x: 400, y: 105))))
        // A branch is not put inside itself.
        let inside = map.drop(of: ["a"], at: CGPoint(x: 300, y: 80), in: layout, reach: 20, size: topicSize, floats: false)
        if case let .child(parent, _, _) = inside?.place { #expect(parent != "a1" && parent != "a") }
    }

    @Test func inTheOutlineTheGapUnderAnExpandedRowIsItsFirstChild() throws {
        let map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
            #""id": "a2", "parent": "a""#, #""id": "b", "parent": "c""#,
        ]))
        let layout = MapLayout.make(map, outlineWidth: 400) { _ in topicSize }
        let a = try #require(layout.frames["a"]), a1 = try #require(layout.frames["a1"])
        let y = (a.maxY + a1.minY) / 2
        // Near `a`'s edge, and left of it: still directly under `a`, which is
        // where the mark is, and so `a`'s first child.
        for x: CGFloat in [5, 25, 40, 100] {
            let drop = map.drop(of: [], at: CGPoint(x: x, y: y), in: layout, reach: 20, size: topicSize, floats: false)
            #expect(drop == MapDrop(place: .child(of: "a", at: 0, side: nil),
                                    mark: .gap(CGPoint(x: 44, y: y), CGPoint(x: 400, y: y))), "\(x)")
        }
        // Above the centre's row is no place.
        #expect(map.drop(of: [], at: CGPoint(x: 10, y: -3), in: layout, reach: 20, size: topicSize, floats: false) == nil)
    }

    @Test func aClimbStopsWhereRowsStillFollow() throws {
        let counter = Counter()
        var map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
            #""id": "a11", "parent": "a1""#, #""id": "a2", "parent": "a""#, #""id": "b", "parent": "c""#,
        ]))
        let added = map.addSummary(of: ["a1", "a2"], newID: counter.next)
        let s = try #require(added)
        let layout = MapLayout.make(map, outlineWidth: 400) { _ in topicSize }
        #expect(layout.order == ["c", "a", "a1", "a11", "a2", s, "b"])
        func gapAfter(_ id: String, before next: String) throws -> CGFloat {
            let one = try #require(layout.frames[id]), other = try #require(layout.frames[next])
            return (one.maxY + other.minY) / 2
        }
        // After `a11`, far left: up to `a1`, whose sibling `a2` still
        // follows, so no further.
        let afterA11 = map.drop(of: [], at: CGPoint(x: 5, y: try gapAfter("a11", before: "a2")), in: layout, reach: 20,
                                size: topicSize, floats: false)
        #expect(afterA11?.place == .child(of: "a", at: 1, side: nil))
        // After `a2`, the summary's row follows: a sibling of `a2` or of any
        // ancestor would land below that row, so the gap is `a2`'s first
        // child.
        let afterA2 = map.drop(of: [], at: CGPoint(x: 5, y: try gapAfter("a2", before: s)), in: layout, reach: 20,
                               size: topicSize, floats: false)
        #expect(afterA2?.place == .child(of: "a2", at: 0, side: nil))
        // After the summary's row, the climb goes to `a`.
        let afterSummary = map.drop(of: [], at: CGPoint(x: 5, y: try gapAfter(s, before: "b")), in: layout, reach: 20,
                                    size: topicSize, floats: false)
        #expect(afterSummary?.place == .child(of: "c", at: 1, side: nil))
    }

    @Test func everyGapInTheOutlineLandsWhereItsMarkIs() throws {
        let counter = Counter()
        var map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
            #""id": "a11", "parent": "a1""#, #""id": "a2", "parent": "a""#, #""id": "b", "parent": "c""#,
            #""id": "b1", "parent": "b""#, #""id": "d", "parent": "c""#,
        ]))
        let added = map.addSummary(of: ["a1", "a2"], newID: counter.next)
        _ = try #require(added)
        let layout = MapLayout.make(map, outlineWidth: 400) { _ in topicSize }
        let rows = layout.order.filter { $0 != "d" }
        var landed = 0
        for (at, row) in rows.enumerated() {
            let frame = try #require(layout.frames[row])
            let next = at + 1 < rows.count ? layout.frames[rows[at + 1]] : nil
            let y = next.map { (frame.maxY + $0.minY) / 2 } ?? frame.maxY + 3
            for x: CGFloat in [2, 15, 30, 40, 50, 60, 70, 90, 140] {
                let drop = map.drop(of: ["d"], at: CGPoint(x: x, y: y), in: layout, reach: 20, size: topicSize,
                                    floats: false)
                guard let drop else { continue }
                guard case let .gap(start, _) = drop.mark else {
                    Issue.record("a gap after \(row) at \(x) is marked \(drop.mark)")
                    continue
                }
                #expect(start.y == y)
                var moved = map
                let didMove = moved.move(["d"], to: drop.place)
                #expect(didMove, "after \(row) at \(x)")
                let after = MapLayout.make(moved, outlineWidth: 400) { _ in topicSize }
                let index = try #require(after.order.firstIndex(of: row))
                #expect(index + 1 < after.order.count && after.order[index + 1] == "d",
                        "after \(row) at \(x): \(drop.place) puts d at \(after.order)")
                // It lands with the leading edge the mark gives it.
                #expect(after.frames["d"]?.minX == start.x, "after \(row) at \(x)")
                landed += 1
            }
        }
        #expect(landed > 40)
    }

    @Test func theOutlineHasNoRelationshipsOrBoundariesToHit() throws {
        let counter = Counter()
        var map = try threeMain()
        let addedBoundary = map.addBoundary(around: ["a", "b"], newID: counter.next)
        let addedRelation = map.addRelation(from: "a", to: "d", newID: counter.next)
        _ = try #require(addedBoundary)
        _ = try #require(addedRelation)
        let outline = MapLayout.make(map, outlineWidth: 400) { _ in topicSize }
        #expect(outline.isOutline && !layOut(map).isOutline)
        let a = try #require(outline.frames["a"]), d = try #require(outline.frames["d"])
        let curve = MapCurve.relation(from: a, to: d)
        #expect(map.relation(at: curve.middle, in: outline, within: 400) == nil)
        #expect(outline.boundary(at: a.origin, within: 400) == nil)
    }

    @Test func aTopicPutBackInItsOwnGapLeavesTheMapAsItWas() throws {
        let map = try read(mapJSON([
            #""id": "c""#, #""id": "r1", "parent": "c", "side": "right""#, #""id": "l1", "parent": "c", "side": "left""#,
            #""id": "l11", "parent": "l1""#, #""id": "r2", "parent": "c", "side": "right""#,
            #""id": "l2", "parent": "c", "side": "left""#, #""id": "r21", "parent": "r2""#, #""id": "r22", "parent": "r2""#,
        ]))
        let layout = layOut(map)
        for id in layout.order where id != map.rootID {
            let frame = try #require(layout.frames[id])
            // Beside itself: over itself it lands nowhere.
            #expect(map.drop(of: [id], at: middle(frame), in: layout, reach: 20, size: topicSize) == nil, "\(id)")
            let drop = map.drop(of: [id], at: CGPoint(x: frame.minX - 3, y: frame.midY), in: layout, reach: 20, size: topicSize)
            let place = try #require(drop?.place, "\(id)")
            var moved = map
            _ = moved.move([id], to: place)
            #expect(moved == map, "\(id): \(place) gives \(moved.children(of: "c"))")
        }
    }

    // MARK: Relationships

    @Test func aRelationshipsCurveLeavesTheNearerEdges() throws {
        let from = CGRect(x: 0, y: 0, width: 80, height: 30)
        let across = MapCurve.relation(from: from, to: CGRect(x: 200, y: 100, width: 80, height: 30))
        #expect(across.start == CGPoint(x: 80, y: 15) && across.end == CGPoint(x: 200, y: 115))
        let back = MapCurve.relation(from: CGRect(x: 200, y: 100, width: 80, height: 30), to: from)
        #expect(back.start == CGPoint(x: 200, y: 115) && back.end == CGPoint(x: 80, y: 15))
        let below = MapCurve.relation(from: from, to: CGRect(x: 10, y: 200, width: 80, height: 30))
        #expect(below.start == CGPoint(x: 40, y: 30) && below.end == CGPoint(x: 50, y: 200))
        let above = MapCurve.relation(from: from, to: CGRect(x: 10, y: -200, width: 80, height: 30))
        #expect(above.start == CGPoint(x: 40, y: 0) && above.end == CGPoint(x: 50, y: -170))

        // Bowed to one side: its controls lie off the straight line, both
        // on the same side of it.
        for curve in [across, below] {
            let dx = curve.end.x - curve.start.x, dy = curve.end.y - curve.start.y
            func side(_ point: CGPoint) -> CGFloat { (point.x - curve.start.x) * dy - (point.y - curve.start.y) * dx }
            #expect(abs(side(curve.control1)) > 1 && side(curve.control1).sign == side(curve.control2).sign)
            #expect(abs(side(curve.middle)) > 1)
            #expect(curve.distance(to: curve.middle) < 0.5)
            #expect(curve.distance(to: curve.start) < 0.001 && curve.distance(to: curve.end) < 0.001)
            #expect(curve.distance(to: CGPoint(x: curve.middle.x, y: curve.middle.y + 1000)) > 500)
        }
    }

    // MARK: A relationship's way

    @Test func aRelationshipGoesRoundATopicBetweenItsEnds() throws {
        let from = CGRect(x: 0, y: 0, width: 80, height: 30), to = CGRect(x: 400, y: 0, width: 80, height: 30)
        // Over the plain curve's middle, which is bowed up to (240, -45).
        let between = CGRect(x: 200, y: -70, width: 80, height: 40)
        let plain = MapCurve.relation(from: from, to: to)
        #expect(plain.crossings(of: [between]) == 1)
        let way = MapCurve.relation(from: from, to: to, avoiding: [between])
        #expect(way != plain && way.crossings(of: [between]) == 0)
        // The next way tried: the same, bowed to the right.
        #expect(way == MapCurve.relationWays(from: from, to: to)[1])
        #expect(way.start == plain.start && way.end == plain.end)
    }

    @Test func withNothingInTheWayItIsTheCurveItAlwaysWas() throws {
        let from = CGRect(x: 0, y: 0, width: 80, height: 30), to = CGRect(x: 200, y: 100, width: 80, height: 30)
        let plain = MapCurve.relation(from: from, to: to)
        #expect(MapCurve.relation(from: from, to: to, avoiding: []) == plain)
        #expect(MapCurve.relation(from: from, to: to, avoiding: [CGRect(x: 600, y: 600, width: 80, height: 30)]) == plain)
        #expect(MapCurve.relationWays(from: from, to: to).first == plain)
        // And a layout with nothing in the way keeps that one.
        let counter = Counter()
        var map = try read(mapJSON([#""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#]))
        let added = map.addRelation(from: "c", to: "a", newID: counter.next)
        let relation = try #require(added)
        let layout = layOut(map)
        let c = try #require(layout.frames["c"]), a = try #require(layout.frames["a"])
        #expect(layout.curves[relation] == MapCurve.relation(from: c, to: a))
    }

    @Test func inAColumnItLeavesFromTheSameEdgeOfBoth() throws {
        // Five topics one above another; a relationship from the first to
        // the last, with the three between in the way of every way that
        // faces.
        let column = (0..<5).map { CGRect(x: 0, y: CGFloat($0) * 50, width: 80, height: 30) }
        let from = column[0], to = column[4], between = Array(column[1...3])
        let way = MapCurve.relation(from: from, to: to, avoiding: between)
        #expect(way.crossings(of: between) == 0)
        let sameEdge = way.start.x == way.end.x && (way.start.x == from.minX || way.start.x == from.maxX)
        #expect(sameEdge, "\(way)")
        #expect(way.start.y == from.midY && way.end.y == to.midY)
        // Its controls are beyond the edge by at least 40.
        #expect(abs(way.control1.x - way.start.x) >= 40 && abs(way.control2.x - way.end.x) >= 40)
    }

    @Test func whenEveryWayCrossesSomethingItTakesTheFewest() throws {
        let from = CGRect(x: 0, y: 0, width: 80, height: 30), to = CGRect(x: 400, y: 0, width: 80, height: 30)
        let ways = MapCurve.relationWays(from: from, to: to)
        // One topic over everything round them: every way crosses it.
        let all = CGRect(x: -1000, y: -1000, width: 3000, height: 3000)
        #expect(ways.allSatisfy { $0.crossings(of: [all]) == 1 })
        #expect(MapCurve.relation(from: from, to: to, avoiding: [all]) == ways[0], "a tie goes to the first")
        // A second only the plain curve crosses: the next way crosses fewer.
        let onPlain = CGRect(x: 230, y: -55, width: 20, height: 20)
        #expect(ways[0].crossings(of: [all, onPlain]) == 2 && ways[1].crossings(of: [all, onPlain]) == 1)
        let way = MapCurve.relation(from: from, to: to, avoiding: [all, onPlain])
        #expect(way == ways[1])
    }

    @Test func aTopicOneLineHighIsCrossedThoughNoSampledPointFallsInIt() throws {
        // Seen in the snapshot: a long curve stepped over a topic between
        // two of its sampled points.
        let from = CGRect(x: 0, y: 0, width: 80, height: 30), to = CGRect(x: 2000, y: 0, width: 80, height: 30)
        let plain = MapCurve.relation(from: from, to: to)
        let samples = (1...MapCurve.samples).map { plain.point(at: CGFloat($0) / CGFloat(MapCurve.samples + 1)) }
        // A thin topic across the curve's middle, between two samples.
        let one = samples[23], two = samples[24]
        let x = (one.x + two.x) / 2
        let thin = CGRect(x: x - 2, y: min(one.y, two.y) - 10, width: 4, height: abs(one.y - two.y) + 20)
        #expect(!samples.contains { thin.contains($0) })
        #expect(plain.crossings(of: [thin]) == 1)
        // A topic the curve only touches at its edge is not crossed.
        #expect(!MapCurve.segment(CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), passesThrough: CGRect(x: 0, y: 0, width: 10, height: 10)))
        #expect(MapCurve.segment(CGPoint(x: -5, y: 5), CGPoint(x: 15, y: 5), passesThrough: CGRect(x: 0, y: 0, width: 10, height: 10)))
    }

    @MainActor @Test func whatIsDrawnAndWhatIsHitAreTheSameCurve() throws {
        // `a` to `d` down a column, with `b` between them in the way of the
        // plain curve.
        var map = try threeMain()
        let counter = Counter()
        let added = map.addRelation(from: "a", to: "d", newID: counter.next)
        let id = try #require(added)
        map.setTitle(id, MindMapDocument.inline("then"))
        let harness = MapHarness(map.json)
        let controller = harness.map
        let layout = controller.layout
        let relation = try #require(controller.document.relations.first { $0.id == id })
        let kept = try #require(layout.curves[id])
        let a = try #require(layout.frames["a"]), d = try #require(layout.frames["d"]), b = try #require(layout.frames["b"])
        let plain = MapCurve.relation(from: a, to: d)
        #expect(plain.crossings(of: [b]) == 1 && kept.crossings(of: [b]) == 0)
        #expect(layout.curve(of: relation) == kept)
        // Hit on the kept curve, and not on the plain one where they part.
        #expect(controller.document.relation(at: kept.point(at: 0.5), in: layout, within: 2) == id)
        #expect(kept.distance(to: plain.middle) > 4)
        #expect(controller.document.relation(at: plain.middle, in: layout, within: 2) == nil)
        // Its words, drawn and clicked on the kept curve, and its room to be drawn again.
        let size = try #require(controller.relationWordsSize(relation))
        let box = try #require(layout.wordsBox(of: relation, size: size))
        #expect(kept.distance(to: CGPoint(x: box.midX, y: box.midY)) < 0.5)
        // Placed once with the layout, where the rule puts them.
        let placed = try #require(layout.words[id])
        #expect(placed.box == box && placed.place == layout.wordsFraction(on: kept, size: size))
        #expect(placed.box == kept.wordsBox(at: placed.place, size: size))
        let room = try #require(controller.displayRect(of: id))
        #expect(room.contains(kept.hull))
        // The words typed where they are drawn.
        controller.select([id])
        harness.key(36, "\r", .command)
        let typed = try #require(controller.titleRect(of: id))
        #expect(kept.distance(to: CGPoint(x: typed.midX, y: typed.midY)) < 0.5)
        // The export lays the map out again, the same way.
        let made = controller.makeLayout(root: nil, outlineWidth: nil)
        #expect(made.layout.curves[id] == kept)
        // And the canvas has room for it.
        let bounds = try #require(layout.bounds)
        #expect(bounds.contains(kept.hull))
    }

    @Test func withMoreThanTwoHundredRelationshipsShowingEachTakesThePlainCurve() throws {
        // Twenty-one main topics down a column, and a relationship from the
        // first to the third, with the second in the way of its plain curve.
        var topics = [#""id": "c", "structure": "right""#]
        topics += (0..<21).map { #""id": "t\#($0)", "parent": "c""# }
        topics.append(#""id": "under", "parent": "t20""#)
        var map = try read(mapJSON(topics))
        let counter = Counter()
        var pairs: [(String, String)] = [("t0", "t2")]
        for from in 0..<21 {
            for to in 0..<21 where from != to && !(from == 0 && to == 2) { pairs.append(("t\(from)", "t\(to)")) }
        }
        for (from, to) in pairs.prefix(200) { map.addRelation(from: from, to: to, newID: counter.next) }
        #expect(map.relations.count == 200)
        let words: (MapRelation) -> CGSize? = { _ in CGSize(width: 60, height: 14) }
        func layOutWithWords() -> MapLayout {
            MapLayout.make(map, words: words) { _ in topicSize }
        }
        func plain(_ relation: MapRelation, in layout: MapLayout) -> MapCurve? {
            guard let from = layout.frames[relation.from], let to = layout.frames[relation.to] else { return nil }
            return MapCurve.relation(from: from, to: to)
        }
        let first = map.relations[0]

        // Two hundred: each is still given the way that crosses the fewest.
        let routed = layOutWithWords()
        #expect(routed.curves.count == 200)
        let way = try #require(routed.curves[first.id])
        let direct = try #require(plain(first, in: routed))
        let between = try #require(routed.frames["t1"])
        #expect(way != direct && way.crossings(of: [between]) == 0, "round the topic between its ends")

        // One more: every one takes the plain curve, with its words at the middle.
        map.addRelation(from: pairs[200].0, to: pairs[200].1, newID: counter.next)
        let many = layOutWithWords()
        #expect(many.curves.count == 201 && many.words.count == 201)
        for relation in map.relations {
            let curve = try #require(plain(relation, in: many))
            #expect(many.curves[relation.id] == curve, "\(relation.from) to \(relation.to)")
            #expect(many.words[relation.id] == MapWords(place: 0.5, box: curve.wordsBox(at: 0.5, size: CGSize(width: 60, height: 14))))
        }
        // What is asked of the layout afterwards is answered the same way:
        // the words of one that has none yet would go at the middle.
        let firstPlain = try #require(plain(first, in: many))
        #expect(many.wordsFraction(on: firstPlain, size: CGSize(width: 60, height: 14)) == 0.5)
        // The canvas is given no more room than the plain curves need.
        let unrouted = MapLayout.make(map) { _ in topicSize }
        #expect(many.bounds == unrouted.bounds)

        // Only those showing are counted: with an end of one folded out of
        // sight there are two hundred again, and each is routed.
        map.relations[200].to = "under"
        map.setFolded(["t20"], true)
        let folded = layOutWithWords()
        #expect(folded.frames["under"] == nil && folded.curves.count == 200)
        #expect(folded.curves[first.id] == way)
    }

    // MARK: A relationship's words

    /// A relationship from `from` at (0, 0) to `to` at (400, 0), each 80 by
    /// 30, in a layout of those two and `others`. Its curve runs from
    /// (80, 15) to (400, 15), bowed up so that its middle is at (240, -45).
    private func wordsLayout(_ others: [String: CGRect]) -> (MapLayout, MapCurve) {
        var layout = MapLayout()
        layout.frames = ["from": CGRect(x: 0, y: 0, width: 80, height: 30), "to": CGRect(x: 400, y: 0, width: 80, height: 30)]
        layout.frames.merge(others) { one, _ in one }
        layout.order = layout.frames.keys.sorted()
        let curve = MapCurve.relation(from: layout.frames["from"]!, to: layout.frames["to"]!)
        return (layout, curve)
    }

    private let words = CGSize(width: 60, height: 14)

    @Test func aRelationshipsWordsMoveOffATopicBetweenItsEnds() throws {
        // A topic over the middle of the curve, and over the places either
        // side of it out to 0.3 and 0.7.
        let (layout, curve) = wordsLayout(["between": CGRect(x: 200, y: -60, width: 80, height: 30)])
        let middle = curve.middle
        #expect(abs(middle.x - 240) < 0.5 && abs(middle.y + 45) < 0.5)
        let fraction = layout.wordsFraction(on: curve, size: words)
        #expect(fraction == 0.2)
        // Every place tried before it crosses a topic, grown by 2, and it
        // crosses none.
        func crosses(_ t: CGFloat) -> Bool {
            let box = curve.wordsBox(at: t, size: words).insetBy(dx: -2, dy: -2)
            return layout.frames.values.contains { $0.intersects(box) }
        }
        for t in MapLayout.relationWordsPlaces.prefix(while: { $0 != fraction }) {
            #expect(crosses(t), "\(t)")
        }
        #expect(!crosses(fraction))
        // The box is centred on the curve there.
        let box = curve.wordsBox(at: fraction, size: words)
        let point = curve.point(at: fraction)
        #expect(abs(box.midX - point.x) < 0.001 && abs(box.midY - point.y) < 0.001 && box.size == words)
        let relation = MapRelation(id: "r", from: "from", to: "to", title: [])
        #expect(layout.wordsBox(of: relation, size: words) == box)
    }

    @Test func withNoClearPlaceTheyStayAtTheMiddle() throws {
        // A topic over the whole of the curve between its ends.
        let (layout, curve) = wordsLayout(["over": CGRect(x: 80, y: -200, width: 320, height: 200)])
        #expect(layout.wordsFraction(on: curve, size: words) == 0.5)
        let relation = MapRelation(id: "r", from: "from", to: "to", title: [])
        #expect(layout.wordsBox(of: relation, size: words) == curve.wordsBox(at: 0.5, size: words))
    }

    @Test func withNothingInTheWayTheyAreAtTheMiddle() throws {
        let (layout, curve) = wordsLayout([:])
        #expect(layout.wordsFraction(on: curve, size: words) == 0.5)
        // A topic away from the curve is not in the way.
        let (far, farCurve) = wordsLayout(["far": CGRect(x: 200, y: 300, width: 80, height: 30)])
        #expect(far.wordsFraction(on: farCurve, size: words) == 0.5)
    }

    @Test func theyMoveOffAFoldDotToo() throws {
        // Seen in the snapshot: the words sat on a folded topic's count.
        var (layout, curve) = wordsLayout([:])
        layout.toggles["from"] = curve.middle
        let fraction = layout.wordsFraction(on: curve, size: words)
        #expect(fraction != 0.5)
        let box = curve.wordsBox(at: fraction, size: words).insetBy(dx: -2, dy: -2)
        let half = MapMetrics.standard.foldCountHalfWidth, radius = MapMetrics.standard.foldDotRadius
        let dot = CGRect(x: curve.middle.x - half, y: curve.middle.y - radius, width: 2 * half, height: 2 * radius)
        #expect(!box.intersects(dot))
    }

    @Test func aClickOnARelationshipsWordsFindsIt() throws {
        let counter = Counter()
        var map = try threeMain()
        let added = map.addRelation(from: "a", to: "d", newID: counter.next)
        let relation = try #require(added)
        let layout = layOut(map)
        let wide = CGSize(width: 300, height: 14)
        let kept = try #require(map.relations.first { $0.id == relation })
        let box = try #require(layout.wordsBox(of: kept, size: wide))
        // A corner of wide words lies far from the curve, and is still the
        // relationship's when the words are measured.
        let corner = CGPoint(x: box.maxX - 1, y: box.minY + 1)
        #expect(map.relation(at: corner, in: layout, within: 4) == nil)
        #expect(map.relation(at: corner, in: layout, within: 4, words: { $0.id == relation ? wide : nil }) == relation)
    }
}
