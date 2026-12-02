import Foundation
import Testing

@testable import HeraclesApp

struct PaneDropZonesTests {
    private let size = CGSize(width: 1000, height: 600)

    /// Where a point leads in a pane that is at the edge of no group.
    private func place(_ x: CGFloat, _ y: CGFloat, in size: CGSize? = nil) -> PaneDropPlace {
        PaneDropZones.place(at: CGPoint(x: x, y: y), in: size ?? self.size, leafID: "leaf") { _ in ["leaf"] }
    }

    @Test func theMiddleLeadsIntoThePane() {
        #expect(place(500, 300) == .tabs(leafID: "leaf", index: nil))
        #expect(place(301, 300) == .tabs(leafID: "leaf", index: nil))
        #expect(place(500, 181) == .tabs(leafID: "leaf", index: nil))
    }

    @Test func theOuterThreeTenthsLeadToThatSide() {
        #expect(place(100, 300) == .beside(nodeID: "leaf", side: .left))
        #expect(place(299, 300) == .beside(nodeID: "leaf", side: .left))
        #expect(place(950, 300) == .beside(nodeID: "leaf", side: .right))
        #expect(place(500, 50) == .beside(nodeID: "leaf", side: .up))
        #expect(place(500, 590) == .beside(nodeID: "leaf", side: .down))
    }

    @Test func aCornerLeadsToTheSideItIsNearestAsAShareOfThatEdge() {
        #expect(place(100, 100) == .beside(nodeID: "leaf", side: .left), "a third of the way in from the left, over half from the top")
        #expect(place(200, 30) == .beside(nodeID: "leaf", side: .up))
        #expect(place(900, 500) == .beside(nodeID: "leaf", side: .right))
        #expect(place(700, 580) == .beside(nodeID: "leaf", side: .down))
    }

    @Test func aPointOutsideThePaneLeadsToTheSideItIsPast() {
        #expect(place(-5, 300) == .beside(nodeID: "leaf", side: .left))
        #expect(place(500, 610) == .beside(nodeID: "leaf", side: .down))
    }

    @Test func aPaneOfNoSizeLeadsIntoItself() {
        #expect(place(0, 0, in: .zero) == .tabs(leafID: "leaf", index: nil))
    }

    /// A pane whose bottom edge is the edge of two groups, one in the other.
    private func stacked(_ x: CGFloat, _ y: CGFloat, in size: CGSize) -> PaneDropPlace {
        PaneDropZones.place(at: CGPoint(x: x, y: y), in: size, leafID: "leaf") { side in
            side == .down ? ["leaf", "inner", "outer"] : ["leaf"]
        }
    }

    @Test func aBandAtTheEdgeLeadsToTheSideOfAGroup() {
        #expect(stacked(500, 599, in: size) == .beside(nodeID: "outer", side: .down), "the outermost is nearest the edge")
        #expect(stacked(500, 577, in: size) == .beside(nodeID: "outer", side: .down))
        #expect(stacked(500, 570, in: size) == .beside(nodeID: "inner", side: .down))
        #expect(stacked(500, 540, in: size) == .beside(nodeID: "leaf", side: .down))
        #expect(stacked(500, 300, in: size) == .tabs(leafID: "leaf", index: nil))
        #expect(stacked(999, 300, in: size) == .beside(nodeID: "leaf", side: .right), "the other sides have no group")
    }

    @Test func theBandsNeverTakeMoreThanHalfTheEdge() {
        // Thirty points of edge: the two bands have seven and a half each.
        let low = CGSize(width: 1000, height: 100)
        #expect(stacked(500, 97, in: low) == .beside(nodeID: "outer", side: .down))
        #expect(stacked(500, 90, in: low) == .beside(nodeID: "inner", side: .down))
        #expect(stacked(500, 80, in: low) == .beside(nodeID: "leaf", side: .down))
    }

    @Test func aPaneNobodyKnowsLeadsBesideItself() {
        let place = PaneDropZones.place(at: CGPoint(x: 10, y: 300), in: size, leafID: "leaf") { _ in [] }
        #expect(place == .beside(nodeID: "leaf", side: .left))
    }

    @Test func whatIsTinted() {
        let size = CGSize(width: 400, height: 300)
        func tint(_ place: PaneDropPlace?, on node: String = "n") -> CGRect? {
            PaneDropZones.tint(for: place, on: node, in: size)
        }
        #expect(tint(.beside(nodeID: "n", side: .left)) == CGRect(x: 0, y: 0, width: 200, height: 300))
        #expect(tint(.beside(nodeID: "n", side: .right)) == CGRect(x: 200, y: 0, width: 200, height: 300))
        #expect(tint(.beside(nodeID: "n", side: .up)) == CGRect(x: 0, y: 0, width: 400, height: 150))
        #expect(tint(.beside(nodeID: "n", side: .down)) == CGRect(x: 0, y: 150, width: 400, height: 150))
        #expect(tint(.tabs(leafID: "n", index: 2)) == CGRect(x: 0, y: 0, width: 400, height: 300), "the whole pane")
        #expect(tint(.beside(nodeID: "n", side: .left), on: "other") == nil)
        #expect(tint(.tabs(leafID: "n", index: nil), on: "other") == nil)
        #expect(tint(nil) == nil)
    }
}
