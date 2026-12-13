import CoreGraphics
import Foundation
import Testing

@testable import HeraclesApp

// Things for a board, written shortly.

func boardCard(_ id: String, _ x: CGFloat, _ y: CGFloat, width: CGFloat = 320, least: CGFloat = 0, color: BoardColor? = nil, group: String? = nil) -> BoardItem {
    BoardItem(id: id, group: group, kind: .card(frame: CGRect(x: x, y: y, width: width, height: least), color: color, blocks: []))
}

func boardShape(_ id: String, _ frame: CGRect, _ shape: BoardShape = .rectangle, color: BoardColor = .blue, group: String? = nil) -> BoardItem {
    BoardItem(id: id, group: group, kind: .shape(frame: frame, shape: shape, color: color))
}

func boardArrow(_ id: String, _ from: BoardEnd, _ to: BoardEnd, group: String? = nil) -> BoardItem {
    BoardItem(id: id, group: group, kind: .arrow(from: from, to: to, heads: .end, color: .gray))
}

func boardInk(_ id: String, _ points: [CGPoint], group: String? = nil) -> BoardItem {
    BoardItem(id: id, group: group, kind: .ink(points: points, width: 3, color: .red))
}

func boardLink(_ id: String, _ x: CGFloat, _ y: CGFloat, to noteID: String = "note") -> BoardItem {
    BoardItem(id: id, kind: .link(origin: CGPoint(x: x, y: y), width: 260, noteID: noteID))
}

private func close(_ a: CGPoint, _ b: CGPoint) -> Bool { abs(a.x - b.x) < 0.01 && abs(a.y - b.y) < 0.01 }

struct BoardGeometryTests {
    @Test func aCardIsAsTallAsItsTextOrAsItWasPulled() {
        let board = BoardDocument(items: [boardCard("c", 10, 20), boardCard("tall", 0, 0, least: 300), boardLink("l", 5, 5)])
        // The text is 60 tall, with 12 above it and 12 below.
        var layout = BoardLayout(cardHeights: ["c": 60, "tall": 60])
        #expect(board.frame(of: "c", layout) == CGRect(x: 10, y: 20, width: 320, height: 84))
        #expect(board.frame(of: "tall", layout) == CGRect(x: 0, y: 0, width: 320, height: 300))
        layout.cardHeights["tall"] = 400
        #expect(board.frame(of: "tall", layout)?.height == 424, "never shorter than its text")
        #expect(board.frame(of: "l", layout) == CGRect(x: 5, y: 5, width: 260, height: 40))
        // A card nobody has measured yet is a line tall.
        #expect(board.frame(of: "c", BoardLayout())?.height == 44)
        #expect(board.frame(of: "nobody", layout) == nil)
    }

    @Test func anArrowMeetsTheEdgeOfWhatItJoinsOnTheWayToItsMiddle() {
        let frame = CGRect(x: 100, y: 100, width: 200, height: 100)  // middle (200, 150)
        // From the right, the left, above and below.
        #expect(close(BoardGeometry.edge(of: frame, shape: .rectangle, toward: CGPoint(x: 900, y: 150)), CGPoint(x: 300, y: 150)))
        #expect(close(BoardGeometry.edge(of: frame, shape: .rectangle, toward: CGPoint(x: -900, y: 150)), CGPoint(x: 100, y: 150)))
        #expect(close(BoardGeometry.edge(of: frame, shape: .rectangle, toward: CGPoint(x: 200, y: -50)), CGPoint(x: 200, y: 100)))
        #expect(close(BoardGeometry.edge(of: frame, shape: .rectangle, toward: CGPoint(x: 200, y: 950)), CGPoint(x: 200, y: 200)))
        // Toward a corner, the corner.
        #expect(close(BoardGeometry.edge(of: frame, shape: .rectangle, toward: CGPoint(x: 400, y: 250)), CGPoint(x: 300, y: 200)))
        // An ellipse and a diamond are met on their own outlines.
        #expect(close(BoardGeometry.edge(of: frame, shape: .ellipse, toward: CGPoint(x: 900, y: 150)), CGPoint(x: 300, y: 150)))
        let onEllipse = BoardGeometry.edge(of: frame, shape: .ellipse, toward: CGPoint(x: 400, y: 250))
        #expect(abs(pow((onEllipse.x - 200) / 100, 2) + pow((onEllipse.y - 150) / 50, 2) - 1) < 0.001)
        #expect(onEllipse.x < 300 && onEllipse.y < 200, "inside the corner of its frame")
        let onDiamond = BoardGeometry.edge(of: frame, shape: .diamond, toward: CGPoint(x: 400, y: 250))
        #expect(abs(abs(onDiamond.x - 200) / 100 + abs(onDiamond.y - 150) / 50 - 1) < 0.001)
        // Toward its own middle there is no way to go: the middle.
        #expect(close(BoardGeometry.edge(of: frame, shape: .ellipse, toward: CGPoint(x: 200, y: 150)), CGPoint(x: 200, y: 150)))
    }

    @Test func anArrowBetweenTwoThingsRunsFromEdgeToEdge() throws {
        let board = BoardDocument(items: [
            boardShape("a", CGRect(x: 0, y: 0, width: 100, height: 100)),
            boardShape("b", CGRect(x: 300, y: 0, width: 100, height: 100), .ellipse),
            boardArrow("ab", .item("a"), .item("b")),
            boardArrow("free", .item("a"), .point(CGPoint(x: 50, y: 400))),
        ])
        let ends = try #require(board.ends(ofArrow: "ab", BoardLayout()))
        #expect(close(ends.from, CGPoint(x: 100, y: 50)))
        #expect(close(ends.to, CGPoint(x: 300, y: 50)))
        let free = try #require(board.ends(ofArrow: "free", BoardLayout()))
        #expect(close(free.from, CGPoint(x: 50, y: 100)))
        #expect(close(free.to, CGPoint(x: 50, y: 400)))
        // Its frame holds both ends, with room for its head.
        let frame = try #require(board.frame(of: "ab", BoardLayout()))
        #expect(frame.contains(ends.from) && frame.contains(ends.to))
        #expect(board.ends(ofArrow: "a", BoardLayout()) == nil, "a shape is no arrow")
    }

    @Test func anEndThatNamesNothingIsWhereTheArrowWouldHaveBegun() throws {
        let board = BoardDocument(items: [
            boardArrow("lost", .item("nobody"), .point(CGPoint(x: 30, y: 40))),
            boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100)),
            boardArrow("self", .item("s"), .item("s")),
        ])
        let lost = try #require(board.ends(ofArrow: "lost", BoardLayout()))
        #expect(lost.from == .zero)
        #expect(lost.to == CGPoint(x: 30, y: 40))
        let own = try #require(board.ends(ofArrow: "self", BoardLayout()))
        #expect(close(own.from, own.to), "an arrow from a thing to itself has no length")
        #expect(board.bounds(BoardLayout()) != nil)
    }

    @Test func theFrontmostThingUnderAPointIsFound() {
        let board = BoardDocument(items: [
            boardShape("back", CGRect(x: 0, y: 0, width: 400, height: 400)),
            boardCard("card", 100, 100, width: 200, least: 100),
            boardShape("oval", CGRect(x: 500, y: 0, width: 200, height: 100), .ellipse),
            boardShape("gem", CGRect(x: 500, y: 200, width: 200, height: 100), .diamond),
            boardInk("ink", [CGPoint(x: 0, y: 600), CGPoint(x: 100, y: 600), CGPoint(x: 100, y: 700)]),
            boardArrow("arrow", .point(CGPoint(x: 300, y: 600)), .point(CGPoint(x: 400, y: 700))),
            BoardItem(id: "odd", kind: .unknown(.string("?"))),
        ])
        let layout = BoardLayout()
        #expect(board.item(at: CGPoint(x: 150, y: 150), layout, reach: 4) == "card", "the card is in front of the shape")
        #expect(board.item(at: CGPoint(x: 50, y: 50), layout, reach: 4) == "back")
        #expect(board.item(at: CGPoint(x: 450, y: 450), layout, reach: 4) == nil)
        // In the corner of an ellipse's frame, and of a diamond's, is outside the shape.
        #expect(board.item(at: CGPoint(x: 505, y: 5), layout, reach: 4) == nil)
        #expect(board.item(at: CGPoint(x: 600, y: 50), layout, reach: 4) == "oval")
        #expect(board.item(at: CGPoint(x: 510, y: 210), layout, reach: 4) == nil)
        #expect(board.item(at: CGPoint(x: 600, y: 250), layout, reach: 4) == "gem")
        // A stroke and an arrow are found within reach of their line, and not beyond it.
        #expect(board.item(at: CGPoint(x: 50, y: 603), layout, reach: 4) == "ink")
        #expect(board.item(at: CGPoint(x: 50, y: 612), layout, reach: 4) == nil)
        #expect(board.item(at: CGPoint(x: 350, y: 652), layout, reach: 4) == "arrow")
        #expect(board.item(at: CGPoint(x: 350, y: 680), layout, reach: 4) == nil)
    }

    @Test func aBoxSelectsWhatItTouches() {
        let board = BoardDocument(items: [
            boardShape("a", CGRect(x: 0, y: 0, width: 100, height: 100)),
            boardShape("b", CGRect(x: 300, y: 0, width: 100, height: 100)),
            boardInk("i", [CGPoint(x: 0, y: 300), CGPoint(x: 50, y: 350)]),
        ])
        #expect(board.items(touching: CGRect(x: 90, y: 90, width: 20, height: 20), BoardLayout()) == ["a"])
        #expect(Set(board.items(touching: CGRect(x: -10, y: -10, width: 500, height: 500), BoardLayout())) == ["a", "b", "i"])
        #expect(board.items(touching: CGRect(x: 150, y: 150, width: 20, height: 20), BoardLayout()).isEmpty)
        #expect(board.bounds(BoardLayout()) == CGRect(x: 0, y: 0, width: 400, height: 351.5).union(CGRect(x: -1.5, y: 298.5, width: 53, height: 53)))
        #expect(BoardDocument().bounds(BoardLayout()) == nil)
    }

    @Test func howFarAPointIsFromALine() {
        let line = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)]
        #expect(BoardGeometry.distance(from: CGPoint(x: 5, y: 3), toPolyline: line) == 3)
        #expect(BoardGeometry.distance(from: CGPoint(x: 14, y: 3), toPolyline: line) == 5, "past its end, to its end")
        #expect(BoardGeometry.distance(from: CGPoint(x: 3, y: 4), toPolyline: [CGPoint.zero]) == 5)
        #expect(BoardGeometry.distance(from: .zero, toPolyline: []) == .infinity)
    }
}
