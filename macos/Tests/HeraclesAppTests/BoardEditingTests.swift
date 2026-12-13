import CoreGraphics
import Foundation
import Testing

@testable import HeraclesApp

struct BoardEditingTests {
    private let layout = BoardLayout()

    /// Two shapes, an arrow between them, and an arrow from the first to a point.
    private var joined: BoardDocument {
        BoardDocument(items: [
            boardShape("a", CGRect(x: 0, y: 0, width: 100, height: 100)),
            boardShape("b", CGRect(x: 300, y: 0, width: 100, height: 100)),
            boardArrow("ab", .item("a"), .item("b")),
            boardArrow("free", .item("a"), .point(CGPoint(x: 50, y: 400))),
        ])
    }

    @Test func deletingAThingLeavesItsArrowsWhereTheyWereAndUndoPutsThemBack() throws {
        var board = joined
        var history = BoardHistory()
        let before = board
        history.record(board)
        board.remove(["b"], layout)

        #expect(board.items.map(\.id) == ["a", "ab", "free"])
        guard case .arrow(let from, let to, _, _) = try #require(board.item("ab")).kind else { return }
        #expect(from == .item("a"), "the end on what is left stays on it")
        #expect(to == .point(CGPoint(x: 300, y: 50)), "and the other stays where it was, as a point")
        let ends = try #require(board.ends(ofArrow: "ab", layout))
        #expect(ends.from == CGPoint(x: 100, y: 50))

        let undone = history.undo(from: board)
        board = try #require(undone)
        #expect(board == before, "after Undo the arrow is on the thing again")
        let redone = history.redo(from: board)
        board = try #require(redone)
        #expect(board.item("b") == nil)
    }

    @Test func deletingAnArrowWithItsThingDeletesBoth() {
        var board = joined
        board.remove(["a", "ab"], layout)
        #expect(board.items.map(\.id) == ["b", "free"])
        board.remove(["nobody"], layout)
        #expect(board.items.count == 2)
    }

    @Test func movingThingsMovesTheArrowsBetweenThemByFollowing() throws {
        var board = joined
        board.move(["a"], by: CGSize(width: 0, height: 200))
        #expect(board.frame(of: "a", layout) == CGRect(x: 0, y: 200, width: 100, height: 100))
        guard case .arrow(let from, let to, _, _) = try #require(board.item("free")).kind else { return }
        #expect(from == .item("a"))
        #expect(to == .point(CGPoint(x: 50, y: 400)), "an end that is a point stays, unless the arrow itself is moved")
        // The arrow follows what it is on.
        let ends = try #require(board.ends(ofArrow: "ab", layout))
        #expect(ends.from.y > 200)

        board.move(["free", "b"], by: CGSize(width: 10, height: 10))
        guard case .arrow(_, let moved, _, _) = try #require(board.item("free")).kind else { return }
        #expect(moved == .point(CGPoint(x: 60, y: 410)))
        #expect(board.frame(of: "b", layout)?.origin == CGPoint(x: 310, y: 10))
    }

    @Test func aStrokeAndALinkAndACardMoveToo() {
        var board = BoardDocument(items: [
            boardInk("i", [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 10)]), boardLink("l", 5, 5), boardCard("c", 1, 2),
        ])
        board.move(["i", "l", "c"], by: CGSize(width: 100, height: -50))
        #expect(board.items[0].kind == .ink(points: [CGPoint(x: 100, y: -50), CGPoint(x: 110, y: -40)], width: 3, color: .red))
        #expect(board.items[1].kind == .link(origin: CGPoint(x: 105, y: -45), width: 260, noteID: "note"))
        #expect(board.frame(of: "c", layout)?.origin == CGPoint(x: 101, y: -48))
    }

    @Test func aCardIsSizedByItsWidthAndItsLeastHeight() {
        var board = BoardDocument(items: [boardCard("c", 0, 0), boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100)), boardLink("l", 0, 0)])
        board.resize("c", to: CGRect(x: 10, y: 20, width: 500, height: 260))
        #expect(board.items[0].kind == .card(frame: CGRect(x: 10, y: 20, width: 500, height: 260), color: nil, blocks: []))
        // Never smaller than forty points.
        board.resize("c", to: CGRect(x: 10, y: 20, width: 5, height: 0))
        #expect(board.items[0].kind == .card(frame: CGRect(x: 10, y: 20, width: 40, height: 0), color: nil, blocks: []))
        board.resize("s", to: CGRect(x: 1, y: 2, width: 3, height: 4))
        #expect(board.items[1].kind == .shape(frame: CGRect(x: 1, y: 2, width: 40, height: 40), shape: .rectangle, color: .blue))
        board.resize("l", to: CGRect(x: 7, y: 8, width: 300, height: 999))
        #expect(board.items[2].kind == .link(origin: CGPoint(x: 7, y: 8), width: 300, noteID: "note"))
    }

    @Test func bringingToFrontAndSendingToBackKeepTheOrderAmongThoseMoved() {
        var board = BoardDocument(items: ["a", "b", "c", "d", "e"].map { boardCard($0, 0, 0) })
        board.bringToFront(["b", "d"])
        #expect(board.items.map(\.id) == ["a", "c", "e", "b", "d"])
        board.sendToBack(["e", "d"])
        #expect(board.items.map(\.id) == ["e", "d", "a", "c", "b"])
        board.bringToFront([])
        board.sendToBack(["nobody"])
        #expect(board.items.map(\.id) == ["e", "d", "a", "c", "b"])
    }

    @Test func groupingGroupsMakesOneGroupAndASelectionTakesTheWholeGroup() {
        var board = BoardDocument(items: ["a", "b", "c", "d", "e"].map { boardCard($0, 0, 0) })
        board.group(["a", "b"], as: "g1")
        board.group(["c", "d"], as: "g2")
        #expect(board.withGroups(["a"]) == ["a", "b"])
        #expect(board.withGroups(["e"]) == ["e"])
        // One of each group, and a loose one: all five are one group.
        board.group(["a", "c", "e"], as: "g3")
        #expect(Set(board.items.map(\.group)) == ["g3"])
        #expect(board.withGroups(["d"]) == ["a", "b", "c", "d", "e"])
        // One thing alone is no group.
        var single = BoardDocument(items: [boardCard("x", 0, 0)])
        single.group(["x"], as: "g")
        #expect(single.items[0].group == nil)
    }

    @Test func ungroupingLeavesNoGroupOfOne() {
        var board = BoardDocument(items: ["a", "b", "c"].map { boardCard($0, 0, 0, group: "g") } + [boardCard("d", 0, 0)])
        board.ungroup(["a"])
        #expect(board.items.allSatisfy { $0.group == nil }, "ungrouping one of a group ungroups the group")

        var two = BoardDocument(items: ["a", "b"].map { boardCard($0, 0, 0, group: "g") })
        two.remove(["a"], layout)
        #expect(two.items.map(\.group) == [nil], "a group that is left with one thing is no group")
    }

    @Test func aCopyKeepsItsArrowsAndGroupsAmongItselfAndLetsGoOfTheRest() throws {
        var board = joined
        board.group(["a", "b"], as: "g")
        // The first shape and both arrows, without the second shape.
        let copy = board.copied(["a", "ab", "free"], layout)
        #expect(copy.items.map(\.id) == ["a", "ab", "free"])
        #expect(copy.items[0].group == nil, "one of a group, copied alone, is in no group")
        guard case .arrow(let from, let to, _, _) = copy.items[1].kind else { return }
        #expect(from == .item("a"))
        #expect(to == .point(CGPoint(x: 300, y: 50)), "an end on what was not copied is a point where it was")

        var ids = 0
        let pasted = board.paste(copy, by: CGSize(width: 16, height: 16)) {
            ids += 1
            return "new\(ids)"
        }
        #expect(pasted == ["new1", "new2", "new3"])
        #expect(board.items.map(\.id) == ["a", "b", "ab", "free", "new1", "new2", "new3"], "in front, in their order")
        #expect(board.frame(of: "new1", layout) == CGRect(x: 16, y: 16, width: 100, height: 100))
        guard case .arrow(let newFrom, let newTo, _, _) = try #require(board.item("new2")).kind else { return }
        #expect(newFrom == .item("new1"), "the copy's arrow is on the copy")
        #expect(newTo == .point(CGPoint(x: 316, y: 66)))
        #expect(board.item("a")?.group == "g", "what was copied from is as it was")
    }

    @Test func aGroupCopiedWholeIsAGroupOfItsOwn() {
        var board = BoardDocument(items: ["a", "b"].map { boardCard($0, 0, 0, group: "g") })
        let copy = board.copied(["a", "b"], layout)
        var ids = 0
        let pasted = board.paste(copy, by: .zero) {
            ids += 1
            return "new\(ids)"
        }
        let groups = Set(board.items.filter { pasted.contains($0.id) }.map(\.group))
        #expect(groups.count == 1)
        #expect(groups != ["g"] && groups != [nil], "the copies are grouped with each other, not with what they were copied from")
    }

    @Test func pastingTwiceMakesThingsWithIdsOfTheirOwn() {
        var board = BoardDocument(items: [boardCard("a", 0, 0)])
        let copy = board.copied(["a"], layout)
        let first = board.paste(copy, by: CGSize(width: 16, height: 16))
        let second = board.paste(copy, by: CGSize(width: 32, height: 32))
        #expect(first.isDisjoint(with: second))
        #expect(Set(board.items.map(\.id)).count == 3)
    }

    @Test func colourReachesWhatHasOneAndNoColourOnlyCards() {
        var board = BoardDocument(items: [
            boardCard("c", 0, 0, color: .yellow), boardShape("s", .zero), boardArrow("a", .point(.zero), .point(.zero)),
            boardInk("i", []), boardLink("l", 0, 0),
        ])
        board.setColor(.pink, of: ["c", "s", "a", "i", "l"])
        #expect(board.items[0].kind == .card(frame: CGRect(x: 0, y: 0, width: 320, height: 0), color: .pink, blocks: []))
        #expect(board.items[1].kind == .shape(frame: .zero, shape: .rectangle, color: .pink))
        #expect(board.items[2].kind == .arrow(from: .point(.zero), to: .point(.zero), heads: .end, color: .pink))
        #expect(board.items[3].kind == .ink(points: [], width: 3, color: .pink))
        board.setColor(nil, of: ["c", "s"])
        #expect(board.items[0].kind == .card(frame: CGRect(x: 0, y: 0, width: 320, height: 0), color: nil, blocks: []))
        #expect(board.items[1].kind == .shape(frame: .zero, shape: .rectangle, color: .pink), "a shape always has a colour")
    }

    @Test func anArrowsEndIsPutOnAThingAndTakenOff() {
        var board = joined
        board.setEnd(.point(CGPoint(x: 9, y: 9)), ofArrow: "ab", from: true)
        board.setEnd(.item("a"), ofArrow: "ab", from: false)
        #expect(board.items[2].kind == .arrow(from: .point(CGPoint(x: 9, y: 9)), to: .item("a"), heads: .end, color: .gray))
        board.setEnd(.item("a"), ofArrow: "a", from: true)
        #expect(board.items[0].kind == .shape(frame: CGRect(x: 0, y: 0, width: 100, height: 100), shape: .rectangle, color: .blue))
    }

    @Test func aHundredStepsAreKeptAndANewStepEndsWhatCouldBeRedone() throws {
        var history = BoardHistory()
        #expect(!history.canUndo && !history.canRedo)
        #expect(history.undo(from: BoardDocument()) == nil)
        for step in 0..<130 {
            history.record(BoardDocument(items: [boardCard("c", CGFloat(step), 0)]))
        }
        var board = BoardDocument(items: [boardCard("c", 130, 0)])
        var undone = 0
        while let before = history.undo(from: board) {
            board = before
            undone += 1
        }
        #expect(undone == BoardHistory.limit)
        #expect(board.frame(of: "c", BoardLayout())?.minX == 30, "the oldest thirty are gone")
        #expect(history.canRedo)
        let redone = history.redo(from: board)
        board = try #require(redone)
        #expect(board.frame(of: "c", BoardLayout())?.minX == 31)
        // Something new is done: what was undone can no longer be redone.
        history.record(board)
        #expect(!history.canRedo)
        history.clear()
        #expect(!history.canUndo)
    }
}
