import CoreGraphics
import Foundation
import Testing

@testable import HeraclesApp

struct BoardSnapTests {
    private let other = CGRect(x: 100, y: 100, width: 200, height: 100)  // edges 100, 300; middles 200, 150

    @Test func anEdgeCatchesOnAnEdgeWithinReachAndNotBeyond() {
        // Four points short of lining up left edges.
        let near = BoardSnap.move(CGRect(x: 96, y: 400, width: 50, height: 50), among: [other], reach: 6)
        #expect(near.offset == CGSize(width: 4, height: 0))
        #expect(near.guides == [BoardGuide(isVertical: true, position: 100, from: 100, to: 450)])
        // Seven points away is beyond reach.
        let far = BoardSnap.move(CGRect(x: 93, y: 400, width: 50, height: 50), among: [other], reach: 6)
        #expect(far.offset == .zero)
        #expect(far.guides.isEmpty)
        // A right edge on a left edge, and a top on a bottom, both at once.
        let corner = BoardSnap.move(CGRect(x: 48, y: 203, width: 50, height: 50), among: [other], reach: 6)
        #expect(corner.offset == CGSize(width: 2, height: -3))
        #expect(corner.guides.count == 2)
    }

    @Test func middlesCatchOnMiddles() {
        let snapped = BoardSnap.move(CGRect(x: 178, y: 500, width: 50, height: 50), among: [other], reach: 6)
        #expect(snapped.offset == CGSize(width: -3, height: 0), "its middle, 203, goes to 200")
        #expect(snapped.guides.first?.position == 200)
    }

    @Test func theNearestOfTwoCatchesWins() {
        let second = CGRect(x: 103, y: 600, width: 10, height: 10)
        let snapped = BoardSnap.move(CGRect(x: 101, y: 400, width: 50, height: 50), among: [other, second], reach: 6)
        #expect(snapped.offset.width == -1, "one point from the first, two from the second")
    }

    @Test func nothingToCatchOnMovesNothing() {
        #expect(BoardSnap.move(CGRect(x: 0, y: 0, width: 10, height: 10), among: [], reach: 6).offset == .zero)
        #expect(BoardSnap.edge(50, vertical: true, among: [], reach: 6).value == 50)
    }

    @Test func oneEdgeBeingDraggedCatchesToo() {
        let snapped = BoardSnap.edge(297, vertical: true, among: [other], reach: 6)
        #expect(snapped.value == 300)
        #expect(snapped.guide?.isVertical == true)
        let level = BoardSnap.edge(152, vertical: false, among: [other], reach: 6)
        #expect(level.value == 150)
        #expect(level.guide?.isVertical == false)
        #expect(BoardSnap.edge(290, vertical: true, among: [other], reach: 6).guide == nil)
    }

    @Test func aStrokeIsThinnedAndKeepsItsEnds() {
        let line = (0...199).map { CGPoint(x: CGFloat($0), y: 0) }
        #expect(BoardInk.thinned(line) == [CGPoint(x: 0, y: 0), CGPoint(x: 199, y: 0)])
        // A corner is kept.
        let bent = (0...50).map { CGPoint(x: CGFloat($0), y: 0) } + (1...50).map { CGPoint(x: 50, y: CGFloat($0)) }
        #expect(BoardInk.thinned(bent) == [CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 0), CGPoint(x: 50, y: 50)])
        // A wobble smaller than the tolerance goes, a larger one stays.
        let wobble = [CGPoint(x: 0, y: 0), CGPoint(x: 5, y: 0.3), CGPoint(x: 10, y: 0), CGPoint(x: 15, y: 4), CGPoint(x: 20, y: 0)]
        #expect(BoardInk.thinned(wobble) == [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 15, y: 4), CGPoint(x: 20, y: 0)])
        // Too few to thin come back as they are.
        #expect(BoardInk.thinned([CGPoint(x: 1, y: 1)]) == [CGPoint(x: 1, y: 1)])
        #expect(BoardInk.thinned([]).isEmpty)
        // A stroke that ends where it began keeps its shape.
        let loop = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 0, y: 10), CGPoint(x: 0, y: 0)]
        #expect(BoardInk.thinned(loop) == loop)
    }

    @Test func aStrokesPathGoesFromItsFirstPointToItsLast() {
        let points = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 20, y: 0)]
        let path = BoardInk.path(points)
        #expect(path.currentPoint == CGPoint(x: 20, y: 0))
        #expect(path.boundingBox.minX == 0 && path.boundingBox.maxX == 20)
        #expect(BoardInk.path([]).isEmpty)
        // One point is a dot: something to draw.
        #expect(!BoardInk.path([CGPoint(x: 5, y: 5)]).isEmpty)
    }
}
