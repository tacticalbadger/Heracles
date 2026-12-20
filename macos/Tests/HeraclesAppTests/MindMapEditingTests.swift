import CoreGraphics
import Foundation
import Testing

@testable import HeraclesApp

/// A document of topics, each given as its attributes, and other nodes after.
private func mapJSON(_ topics: [String], _ others: [String] = []) -> String {
    let nodes = topics.map { #"{"type": "mindTopic", "attrs": {\#($0)}}"# } + others
    return #"{"type": "doc", "content": ["# + nodes.joined(separator: ",") + "]}"
}

private func boundaryJSON(_ id: String, _ topics: [String]) -> String {
    let names = topics.map { "\"\($0)\"" }.joined(separator: ", ")
    return #"{"type": "mindBoundary", "attrs": {"id": "\#(id)", "topics": [\#(names)]}}"#
}

private func relationJSON(_ id: String, _ from: String, _ to: String) -> String {
    #"{"type": "mindRelation", "attrs": {"id": "\#(id)", "from": "\#(from)", "to": "\#(to)"}}"#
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
    let map = try #require(MindMapDocument(json: json))
    #expect(MindMapDocument(json: map.json) == map, "the map to start from is whole")
    return map
}

/// A centre `c` with children `a`, `b`, `c2` and `d` in a map of one side,
/// so that runs are plain.
private let fourInARow = mapJSON([
    #""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
    #""id": "c2", "parent": "c""#, #""id": "d", "parent": "c""#,
])

struct MindMapEditingTests {
    // MARK: New topics

    @Test func aNewChildOfAFoldedTopicUnfoldsIt() throws {
        let counter = Counter()
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c", "folded": true"#, #""id": "a1", "parent": "a""#]))
        let id = map.addChild(of: "a", newID: counter.next)
        #expect(id == "n1")
        #expect(map.children(of: "a") == ["a1", "n1"])
        #expect(map.topic("a")?.folded == false)
        let first = map.addChild(of: "a", at: 0, newID: counter.next)
        #expect(first == "n2")
        #expect(map.children(of: "a") == ["n2", "a1", "n1"])
        let none = map.addChild(of: "ghost", newID: counter.next)
        #expect(none == nil)
    }

    @Test func aNewMainTopicGetsTheSideGivenElseTheSideWithFewerAndRightOnATie() {
        let counter = Counter()
        var map = MindMapDocument(newID: counter.next)
        var made: [String] = []
        for _ in 0..<3 {
            if let id = map.addChild(of: "n1", newID: counter.next) { made.append(id) }
        }
        let given = map.addChild(of: "n1", side: .right, newID: counter.next)
        let next = map.addChild(of: "n1", newID: counter.next)
        #expect(made.map { map.topic($0)?.side } == [.right, .left, .right])
        #expect(given.flatMap { map.topic($0)?.side } == .right)
        #expect(next.flatMap { map.topic($0)?.side } == .left)
    }

    @Test func aNewMainTopicLeavesTheOthersOnTheirSides() throws {
        // `a` and `b` have no side of their own: `a` is right and `b` left by
        // counting. A topic put before them does not turn them round.
        let counter = Counter()
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#]))
        let madeId = map.addChild(of: "c", at: 0, side: .left, newID: counter.next)
        let id = try #require(madeId)
        #expect(map.side(of: id) == .left)
        #expect(map.side(of: "a") == .right)
        #expect(map.side(of: "b") == .left)
    }

    @Test func aNewMainTopicGetsTheFirstColourTheFewestMainTopicsHave() throws {
        let counter = Counter()
        var fresh = MindMapDocument(newID: counter.next)
        var colours: [BoardColor?] = []
        for _ in 0..<10 {
            let id = fresh.addChild(of: "n1", newID: counter.next)
            colours.append(id.flatMap { fresh.topic($0)?.color })
        }
        #expect(colours == MindMapDocument.branchColors + [.blue])

        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c", "color": "blue""#,
                                    #""id": "b", "parent": "c", "color": "blue""#, #""id": "a1", "parent": "a", "color": "green""#]))
        let id = map.addChild(of: "c", newID: counter.next)
        #expect(id.flatMap { map.topic($0)?.color } == .green, "a colour below the main topics does not count")
    }

    @Test func noOtherNewTopicGetsAColourOrASide() throws {
        let counter = Counter()
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c", "side": "left""#, #""id": "a1", "parent": "a""#,
                                    #""id": "f", "x": 0, "y": 0"#]))
        var made: [String?] = []
        made.append(map.addChild(of: "a", side: .left, newID: counter.next))
        made.append(map.addSibling(of: "a1", newID: counter.next))
        made.append(map.addParent(of: "a1", newID: counter.next))
        made.append(map.addSibling(of: "f", newID: counter.next))
        made.append(map.addChild(of: "f", newID: counter.next))
        made.append(map.addFloating(at: CGPoint(x: 5, y: 5), newID: counter.next))
        made.append(map.addSummary(of: ["a1"], newID: counter.next))
        #expect(made.allSatisfy { $0 != nil })
        for id in made.compactMap({ $0 }) {
            #expect(map.topic(id)?.color == nil, "\(id)")
            #expect(map.topic(id)?.side == nil, "\(id)")
        }

        var oneSided = try read(mapJSON([#""id": "c", "structure": "org""#]))
        let madeMain = oneSided.addChild(of: "c", side: .left, newID: counter.next)
        let main = try #require(madeMain)
        #expect(oneSided.topic(main)?.color == .blue, "a main topic gets a colour whatever the centre's shape")
        #expect(oneSided.topic(main)?.side == nil, "only a map has sides")
        let madeSibling = oneSided.addSibling(of: main, newID: counter.next)
        let madeParent = oneSided.addParent(of: main, newID: counter.next)
        let sibling = try #require(madeSibling)
        let parent = try #require(madeParent)
        #expect(oneSided.topic(sibling)?.color == .green)
        #expect(oneSided.topic(parent)?.color == .blue, "counted once the old one is under it")
        #expect(oneSided.topic(sibling)?.side == nil)
        #expect(oneSided.topic(parent)?.side == nil)
        let madeDeeper = oneSided.addChild(of: main, newID: counter.next)
        let deeper = try #require(madeDeeper)
        #expect(oneSided.topic(deeper)?.color == nil)
        #expect(oneSided.topic(deeper)?.side == nil)
    }

    @Test func addingASiblingOfTheCentreAddsAChild() {
        let counter = Counter()
        var map = MindMapDocument(newID: counter.next)
        let id = map.addSibling(of: "n1", newID: counter.next)
        #expect(id == "n2")
        #expect(map.children(of: "n1") == ["n2"])
    }

    @Test func aSiblingOfAMainTopicIsOnItsSide() throws {
        let counter = Counter()
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c", "side": "left""#,
                                    #""id": "b", "parent": "c", "side": "right""#, #""id": "a1", "parent": "a""#]))
        let madeBelow = map.addSibling(of: "a", newID: counter.next)
        let below = try #require(madeBelow)
        let madeAbove = map.addSibling(of: "a", above: true, newID: counter.next)
        let above = try #require(madeAbove)
        #expect(map.children(of: "c") == [above, "a", below, "b"])
        #expect(map.topic(below)?.side == .left)
        #expect(map.topic(above)?.side == .left)
        let madeInner = map.addSibling(of: "a1", above: true, newID: counter.next)
        let inner = try #require(madeInner)
        #expect(map.children(of: "a") == [inner, "a1"])
    }

    @Test func aSiblingOfAFloatingTopicFloats48BelowIt() throws {
        let counter = Counter()
        var map = try read(mapJSON([#""id": "c""#, #""id": "f", "x": 10, "y": 20"#, #""id": "g", "x": 0, "y": 0"#]))
        let madeId = map.addSibling(of: "f", newID: counter.next)
        let id = try #require(madeId)
        #expect(map.floating == ["f", id, "g"])
        #expect(map.topic(id)?.position == CGPoint(x: 10, y: 68))
        #expect(map.topic(id)?.parent == nil)
    }

    @Test func aSummarysTopicGetsNoSibling() throws {
        let counter = Counter()
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "s", "parent": "c", "summary": ["a"]"#]))
        let before = map
        let id = map.addSibling(of: "s", newID: counter.next)
        #expect(id == nil)
        #expect(map == before)
    }

    @Test func aNewParentTakesTheOldTopicsPlaceSideAndPosition() throws {
        let counter = Counter()
        var map = try read(mapJSON(
            [#""id": "c""#, #""id": "a", "parent": "c", "side": "left""#, #""id": "b", "parent": "c", "side": "right""#,
             #""id": "f", "x": 5, "y": 6"#, #""id": "g", "x": 0, "y": 0"#],
            [boundaryJSON("frame", ["a"])]))
        let madeParent = map.addParent(of: "a", newID: counter.next)
        let parent = try #require(madeParent)
        #expect(map.children(of: "c") == [parent, "b"])
        #expect(map.children(of: parent) == ["a"])
        #expect(map.topic(parent)?.side == .left)
        #expect(map.topic("a")?.side == nil)
        #expect(map.boundaries.first?.topics == [parent], "a boundary round the old topic is round the new one")

        let madeFloater = map.addParent(of: "f", newID: counter.next)

        let floater = try #require(madeFloater)
        #expect(map.floating == [floater, "g"])
        #expect(map.topic(floater)?.position == CGPoint(x: 5, y: 6))
        #expect(map.topic("f")?.parent == floater)
        #expect(map.topic("f")?.position == nil)
    }

    @Test func theCentreAndASummarysTopicGetNoParent() throws {
        let counter = Counter()
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "s", "parent": "c", "summary": ["a"]"#]))
        let before = map
        let onCentre = map.addParent(of: "c", newID: counter.next)
        let onSummary = map.addParent(of: "s", newID: counter.next)
        #expect(onCentre == nil)
        #expect(onSummary == nil)
        #expect(map == before)
    }

    // MARK: Removing

    @Test func removingATopicTakesEverythingUnderItAndTheBoundariesAndRelationshipsNamed() throws {
        var map = try read(mapJSON(
            [#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#, #""id": "sa", "parent": "a", "summary": ["a1"]"#,
             #""id": "b", "parent": "c""#, #""id": "d", "parent": "c""#],
            [boundaryJSON("g1", ["b"]), boundaryJSON("g2", ["d"]), relationJSON("r1", "b", "d"), relationJSON("r2", "d", "b")]))
        map.remove(["a", "g1", "r1", "c", "ghost"])
        #expect(map.allTopics == ["c", "b", "d"])
        #expect(map.topic("a1") == nil)
        #expect(map.topic("sa") == nil)
        #expect(map.childOrder["a"] == nil)
        #expect(map.boundaries.map(\.id) == ["g2"])
        #expect(map.relations.map(\.id) == ["r2"])
    }

    @Test func removingKeepingChildrenPutsThemWhereTheirParentWas() throws {
        var map = try read(mapJSON(
            [#""id": "c""#, #""id": "a", "parent": "c", "side": "left""#, #""id": "a1", "parent": "a""#, #""id": "a2", "parent": "a""#,
             #""id": "b", "parent": "c", "side": "right""#, #""id": "b1", "parent": "b""#]))
        map.removeKeepingChildren(["a"])
        #expect(map.children(of: "c") == ["a1", "a2", "b"])
        #expect(map.topic("a1")?.parent == "c")
        #expect(map.side(of: "a1") == .left, "they stay on the side their parent was")
        #expect(map.side(of: "a2") == .left)
        #expect(map.topic("a") == nil)
    }

    @Test func aFloatingTopicsChildrenFloatEach48BelowTheLast() throws {
        var map = try read(mapJSON([#""id": "c""#, #""id": "f", "x": 10, "y": 20"#, #""id": "f1", "parent": "f""#,
                                    #""id": "f2", "parent": "f""#, #""id": "g", "x": 0, "y": 0"#]))
        map.removeKeepingChildren(["f"])
        #expect(map.floating == ["f1", "f2", "g"])
        #expect(map.topic("f1")?.position == CGPoint(x: 10, y: 20))
        #expect(map.topic("f2")?.position == CGPoint(x: 10, y: 68))
        #expect(map.topic("f1")?.parent == nil)
    }

    @Test func theCentreIsLeft() throws {
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#]))
        let before = map
        map.removeKeepingChildren(["c"])
        #expect(map == before)
        map.remove(["c"])
        #expect(map == before)
    }

    // MARK: Moving

    @Test func aMoveTakesTheRootsAndLeavesOutTheCentre() throws {
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
                                    #""id": "b", "parent": "c""#]))
        let moved = map.move(["c", "a", "a1"], to: .child(of: "b", at: nil, side: nil))
        #expect(moved)
        #expect(map.children(of: "c") == ["b"])
        #expect(map.children(of: "b") == ["a"])
        #expect(map.children(of: "a") == ["a1"])
        let centreAlone = map.move(["c"], to: .floating(.zero))
        #expect(!centreAlone)
    }

    @Test func aTopicThatComesToHangFromTheCentreGetsABranchColour() throws {
        var map = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "a", "parent": "c", "color": "blue""#,
            #""id": "b", "parent": "c", "color": "green""#, #""id": "a1", "parent": "a""#,
            #""id": "a2", "parent": "a", "color": "red""#, #""id": "x", "parent": "b", "color": "teal""#,
            #""id": "x1", "parent": "x""#, #""id": "x2", "parent": "x""#, #""id": "sx", "parent": "x", "summary": ["x1", "x2"]"#,
        ]))
        // A deeper topic with no colour of its own gets the next one.
        let deeper = map.move(["a1"], to: .child(of: "c", at: nil, side: nil))
        #expect(deeper)
        #expect(map.topic("a1")?.color == .orange)
        // One with a colour of its own keeps it.
        let coloured = map.move(["a2"], to: .child(of: "c", at: nil, side: nil))
        #expect(coloured)
        #expect(map.topic("a2")?.color == .red)
        // A main topic moved among the main topics keeps its own.
        let among = map.move(["b"], to: .child(of: "c", at: 0, side: nil))
        #expect(among)
        #expect(map.children(of: "c").first == "b" && map.topic("b")?.color == .green)
        // A main topic moved under another topic keeps its own.
        let under = map.move(["b"], to: .child(of: "a", at: nil, side: nil))
        #expect(under)
        #expect(map.topic("b")?.color == .green)
        // A summary's topic that comes with what it sums up gets none;
        // those it sums up get one each, counted one after the other.
        let summed = map.move(["x1", "x2"], to: .child(of: "c", at: nil, side: nil))
        #expect(summed)
        #expect(map.topic("sx")?.parent == "c" && map.topic("sx")?.summary == ["x1", "x2"])
        #expect(map.topic("sx")?.color == nil)
        #expect(map.topic("x1")?.color == .green && map.topic("x2")?.color == .purple, "green, which no main topic has now, first")
    }

    @Test func aMainTopicMovedAmongMainTopicsKeepsWhatItHad() throws {
        var map = try read(mapJSON([
            #""id": "c""#, #""id": "a", "parent": "c", "side": "right""#, #""id": "b", "parent": "c", "side": "right""#,
            #""id": "l", "parent": "c", "side": "left""#, #""id": "a1", "parent": "a""#, #""id": "a11", "parent": "a1""#,
            #""id": "f", "x": 0, "y": 0"#,
        ]))
        // Reordered among the main topics: it was there, and gets no colour.
        let reordered = map.move(["b"], to: .child(of: "c", at: 0, side: .right))
        #expect(reordered)
        #expect(map.children(of: "c").first == "b" && map.topic("b")?.color == nil)
        // To the other side of the map: the same.
        let across = map.move(["a"], to: .child(of: "c", at: nil, side: .left))
        #expect(across)
        #expect(map.topic("a")?.side == .left && map.topic("a")?.color == nil)
        // A floating topic dragged to the centre comes to it.
        let floating = map.move(["f"], to: .child(of: "c", at: nil, side: nil))
        #expect(floating)
        #expect(map.topic("f")?.color == .blue)
        // So does a topic outdented onto it.
        map.outdent("a1")
        #expect(map.topic("a1")?.parent == "c" && map.topic("a1")?.color == .green)
    }

    @Test func aMoveUnderAParentThatIsNotThereChangesNothing() throws {
        var map = try read(fourInARow)
        let before = map
        let moved = map.move(["a"], to: .child(of: "ghost", at: nil, side: nil))
        #expect(!moved)
        #expect(map == before)
    }

    @Test func aBranchCannotBeMovedIntoItself() throws {
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
                                    #""id": "a11", "parent": "a1""#, #""id": "b", "parent": "c""#]))
        let before = map
        let intoChild = map.move(["a"], to: .child(of: "a11", at: nil, side: nil))
        let intoSelf = map.move(["a", "b"], to: .child(of: "a", at: 0, side: nil))
        #expect(!intoChild)
        #expect(!intoSelf)
        #expect(map == before)
    }

    @Test func aSummarysTopicMovedBecomesAnOrdinaryOne() throws {
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
                                    #""id": "s", "parent": "c", "summary": ["a"]"#, #""id": "s1", "parent": "s""#]))
        let moved = map.move(["s"], to: .child(of: "b", at: nil, side: nil))
        #expect(moved)
        #expect(map.topic("s")?.summary == nil)
        #expect(map.children(of: "b") == ["s"])
        #expect(map.children(of: "s") == ["s1"])
    }

    @Test func severalTopicsMovedKeepTheirOrder() throws {
        var map = try read(fourInARow)
        let moved = map.move(["d", "a"], to: .child(of: "b", at: nil, side: nil))
        #expect(moved)
        #expect(map.children(of: "b") == ["a", "d"])
        #expect(map.children(of: "c") == ["b", "c2"])
    }

    @Test func aPlaceCountsTheChildrenLeftOnceWhatIsMovedIsTakenOut() throws {
        var map = try read(fourInARow)
        let moved = map.move(["a"], to: .child(of: "c", at: 1, side: nil))
        #expect(moved)
        #expect(map.children(of: "c") == ["b", "a", "c2", "d"])
        let last = map.move(["b"], to: .child(of: "c", at: 3, side: nil))
        #expect(last)
        #expect(map.children(of: "c") == ["a", "c2", "d", "b"])
    }

    @Test func aFloatingPlacePutsTheFirstThereAndEachNext48Below() throws {
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c", "side": "left""#, #""id": "b", "parent": "c""#]))
        let moved = map.move(["a", "b"], to: .floating(CGPoint(x: 100, y: 0.3)))
        #expect(moved)
        #expect(map.floating == ["a", "b"])
        #expect(map.topic("a")?.position == CGPoint(x: 100, y: 0.5))
        #expect(map.topic("b")?.position == CGPoint(x: 100, y: 48.5))
        #expect(map.topic("a")?.side == nil, "a floating topic has no side")

        let back = map.move(["a"], to: .child(of: "c", at: nil, side: .left))
        #expect(back)
        #expect(map.topic("a")?.position == nil)
        #expect(map.topic("a")?.side == .left)
    }

    @Test func shiftSwapsATopicWithTheNextOrPreviousSibling() throws {
        var map = try read(fourInARow)
        map.shift("b", by: 1)
        #expect(map.children(of: "c") == ["a", "c2", "b", "d"])
        map.shift("b", by: -1)
        map.shift("b", by: -1)
        #expect(map.children(of: "c") == ["b", "a", "c2", "d"])
        let before = map
        map.shift("b", by: -1)
        map.shift("c", by: 1)
        #expect(map == before)
    }

    @Test func aMainTopicOfAMapShiftsAmongThoseOnItsSide() throws {
        // `a` and `d` are right and `b` left, by counting.
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#, #""id": "d", "parent": "c""#]))
        map.shift("a", by: 1)
        #expect(map.run(of: "a") == ["d", "a"])
        #expect(map.side(of: "b") == .left)
        #expect(map.side(of: "a") == .right)
    }

    @Test func indentMakesATopicTheLastChildOfTheSiblingBeforeItUnfolded() throws {
        var map = try read(mapJSON([#""id": "c", "structure": "right""#, #""id": "a", "parent": "c", "folded": true"#,
                                    #""id": "a1", "parent": "a""#, #""id": "b", "parent": "c""#]))
        map.indent("b")
        #expect(map.children(of: "a") == ["a1", "b"])
        #expect(map.topic("a")?.folded == false)
        let before = map
        map.indent("a")
        map.indent("a1")
        #expect(map == before, "the first of its siblings is not indented")
    }

    @Test func outdentPutsATopicAfterItsParent() throws {
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c", "side": "left""#, #""id": "a1", "parent": "a""#,
                                    #""id": "a2", "parent": "a""#, #""id": "b", "parent": "c", "side": "right""#]))
        map.outdent("a1")
        #expect(map.children(of: "c") == ["a", "a1", "b"])
        #expect(map.side(of: "a1") == .left)
    }

    @Test func aMainTopicIsNotOutdented() throws {
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "f", "x": 0, "y": 0"#,
                                    #""id": "f1", "parent": "f""#]))
        let before = map
        map.outdent("a")
        map.outdent("c")
        map.outdent("f1")
        #expect(map == before)
    }

    // MARK: Between topics

    @Test func aRelationshipIsNotMadeToItselfToWhatIsMissingOrTwiceOneWay() throws {
        let counter = Counter()
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#]))
        let toItself = map.addRelation(from: "a", to: "a", newID: counter.next)
        let toGhost = map.addRelation(from: "a", to: "ghost", newID: counter.next)
        let made = map.addRelation(from: "a", to: "b", newID: counter.next)
        let again = map.addRelation(from: "a", to: "b", newID: counter.next)
        let back = map.addRelation(from: "b", to: "a", newID: counter.next)
        #expect(toItself == nil)
        #expect(toGhost == nil)
        #expect(made != nil)
        #expect(again == nil)
        #expect(back != nil)
        #expect(map.relations.map { "\($0.from)>\($0.to)" } == ["a>b", "b>a"])
    }

    @Test func aBoundaryOrASummaryIsMadeOnlyOfTopicsThatCanBeGrouped() throws {
        let counter = Counter()
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
                                    #""id": "a1", "parent": "a""#, #""id": "s", "parent": "c", "summary": ["a"]"#,
                                    #""id": "f", "x": 0, "y": 0"#]))
        #expect(map.canGroup(["a1"]))
        #expect(map.canGroup(["a", "a1"]), "what is under a topic of the group is in it already")
        #expect(!map.canGroup(["a1", "b"]))
        #expect(!map.canGroup(["c"]))
        #expect(!map.canGroup(["f"]))
        #expect(!map.canGroup(["s"]))
        #expect(!map.canGroup(["ghost"]))
        #expect(!map.canGroup([]))
        let before = map
        let boundary = map.addBoundary(around: ["a1", "b"], newID: counter.next)
        let summary = map.addSummary(of: ["c"], newID: counter.next)
        #expect(boundary == nil)
        #expect(summary == nil)
        #expect(map == before)
    }

    @Test func aBoundaryIsNotMadeAcrossTheTwoSidesOfAMap() throws {
        let counter = Counter()
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c", "side": "right""#, #""id": "b", "parent": "c", "side": "left""#]))
        #expect(!map.canGroup(["a", "b"]))
        let boundary = map.addBoundary(around: ["a", "b"], newID: counter.next)
        #expect(boundary == nil)
        #expect(map.boundaries.isEmpty)
    }

    @Test func aGroupCoversTheLeastRunHoldingEveryRoot() throws {
        let counter = Counter()
        var map = try read(mapJSON([#""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
                                    #""id": "d", "parent": "c""#, #""id": "e", "parent": "c""#, #""id": "e1", "parent": "e""#]))
        let madeSummary = map.addSummary(of: ["e1", "e", "b"], newID: counter.next)
        let summary = try #require(madeSummary)
        #expect(map.topic(summary)?.summary == ["b", "d", "e"])
        #expect(map.topic(summary)?.parent == "c")
        #expect(map.summaries(of: "c") == [summary])
    }

    @Test func aBoundaryOfTwoWithOneBetweenTakesItIn() throws {
        let counter = Counter()
        var map = try read(fourInARow)
        let madeId = map.addBoundary(around: ["a", "c2"], newID: counter.next)
        let id = try #require(madeId)
        #expect(map.boundaries == [MapBoundary(id: id, topics: ["a", "b", "c2"])])
    }

    @Test func aRunThatWouldCutAcrossAnotherIsWidenedToHoldIt() throws {
        let counter = Counter()
        var map = try read(mapJSON(
            [#""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
             #""id": "d", "parent": "c""#, #""id": "e", "parent": "c""#, #""id": "s", "parent": "c", "summary": ["d", "e"]"#],
            [boundaryJSON("g", ["b", "d"])]))
        let madeWide = map.addBoundary(around: ["a", "b"], newID: counter.next)
        let wide = try #require(madeWide)
        #expect(map.boundaries.last == MapBoundary(id: wide, topics: ["a", "b", "d", "e"]),
                "widened to hold g, and then the summary g cut across")
        let madeInside = map.addBoundary(around: ["b"], newID: counter.next)
        let inside = try #require(madeInside)
        #expect(map.boundaries.last == MapBoundary(id: inside, topics: ["b"]), "one inside another is not widened")
    }

    @Test func aGroupAlreadyThereForTheSameRunIsNotMadeAgain() throws {
        let counter = Counter()
        var map = try read(fourInARow)
        let first = map.addBoundary(around: ["a", "b"], newID: counter.next)
        let second = map.addBoundary(around: ["b", "a"], newID: counter.next)
        let summary = map.addSummary(of: ["a", "b"], newID: counter.next)
        let summaryAgain = map.addSummary(of: ["a", "b"], newID: counter.next)
        #expect(first != nil)
        #expect(second == nil)
        #expect(summary != nil, "a summary is not a boundary")
        #expect(summaryAgain == nil)
        #expect(map.boundaries.count == 1)
        #expect(map.summaries(of: "c").count == 1)
    }

    // MARK: Runs

    @Test func aTopicShiftedAboutInsideABoundaryStaysInIt() throws {
        var map = try read(mapJSON(
            [#""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
             #""id": "c2", "parent": "c""#, #""id": "d", "parent": "c""#],
            [boundaryJSON("g", ["b", "c2"])]))
        map.shift("b", by: 1)
        #expect(map.children(of: "c") == ["a", "c2", "b", "d"])
        #expect(map.boundaries.first?.topics == ["c2", "b"])
    }

    @Test func oneShiftedOutPastItsEdgeIsOut() throws {
        var map = try read(mapJSON(
            [#""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
             #""id": "c2", "parent": "c""#, #""id": "d", "parent": "c""#],
            [boundaryJSON("g", ["b", "c2"])]))
        map.shift("c2", by: 1)
        #expect(map.children(of: "c") == ["a", "b", "d", "c2"])
        #expect(map.boundaries.first?.topics == ["b"], "and d is not in")
    }

    @Test func movingATopicOutOfABoundaryLeavesTheBoundaryRoundTheRest() throws {
        var map = try read(mapJSON(
            [#""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
             #""id": "c2", "parent": "c""#, #""id": "d", "parent": "c""#],
            [boundaryJSON("g", ["a", "b", "c2"])]))
        let moved = map.move(["b"], to: .child(of: "d", at: nil, side: nil))
        #expect(moved)
        #expect(map.boundaries.first?.topics == ["a", "c2"])
    }

    @Test func movingTheOnlyTopicOfASummaryRemovesTheSummaryAndKeepsItsTopicAsAChild() throws {
        var map = try read(mapJSON([#""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
                                    #""id": "s", "parent": "c", "summary": ["a"]"#, #""id": "s1", "parent": "s""#]))
        // Moved under a parent the summary would go with it; floating, it
        // has no siblings to sum up.
        let moved = map.move(["a"], to: .floating(.zero))
        #expect(moved)
        #expect(map.topic("s")?.summary == nil)
        #expect(map.children(of: "c") == ["s", "b"], "where it lay, after what it summed up")
        #expect(map.children(of: "s") == ["s1"])
    }

    @Test func aTopicDroppedBetweenTwoOfABoundaryIsInsideIt() throws {
        var map = try read(mapJSON(
            [#""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
             #""id": "c2", "parent": "c""#, #""id": "d", "parent": "c""#, #""id": "f", "x": 0, "y": 0"#],
            [boundaryJSON("g", ["b", "c2"])]))
        let moved = map.move(["f"], to: .child(of: "c", at: 2, side: nil))
        #expect(moved)
        #expect(map.boundaries.first?.topics == ["b", "f", "c2"])
    }

    @Test func deletingABranchTakesItsRelationshipsAndShrinksItsBoundary() throws {
        var map = try read(mapJSON(
            [#""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
             #""id": "b1", "parent": "b""#, #""id": "d", "parent": "c""#],
            [boundaryJSON("g", ["a", "b", "d"]), relationJSON("r1", "b1", "a"), relationJSON("r2", "a", "d")]))
        map.remove(["b"])
        #expect(map.boundaries.first?.topics == ["a", "d"])
        #expect(map.relations.map(\.id) == ["r2"])
    }

    @Test func undoingItPutsThemBack() throws {
        var map = try read(mapJSON(
            [#""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
             #""id": "b1", "parent": "b""#, #""id": "s", "parent": "c", "summary": ["b"]"#, #""id": "d", "parent": "c""#],
            [boundaryJSON("g", ["b"]), relationJSON("r1", "b1", "a"), relationJSON("r2", "a", "d")]))
        let before = map
        let saved = map.json
        map.remove(["b"])
        #expect(map.boundaries.isEmpty)
        #expect(map.relations.map(\.id) == ["r2"])
        #expect(map.topic("s")?.summary == nil)
        // Undo puts back the map that was kept, and that map is the one
        // that was saved, every boundary, summary and relationship in it.
        map = before
        let reread = try #require(MindMapDocument(json: saved))
        #expect(map == reread)
        #expect(map.boundaries == [MapBoundary(id: "g", topics: ["b"])])
        #expect(map.relations.map(\.id) == ["r1", "r2"])
        #expect(map.topic("s")?.summary == ["b"])
        #expect(map.children(of: "b") == ["b1"])
    }

    @Test func deletingEveryTopicASummarySumsUpLeavesItsTopicAndItsChildren() throws {
        var map = try read(mapJSON([#""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
                                    #""id": "d", "parent": "c""#, #""id": "s", "parent": "c", "summary": ["a", "b"]"#,
                                    #""id": "s1", "parent": "s""#]))
        map.remove(["a", "b"])
        #expect(map.topic("s")?.summary == nil)
        #expect(map.children(of: "c") == ["s", "d"])
        #expect(map.children(of: "s") == ["s1"])
    }

    @Test func changingAMapToOneSideTakesInWhatComesToLieBetween() throws {
        var map = try read(mapJSON(
            [#""id": "c""#, #""id": "a", "parent": "c", "side": "right""#, #""id": "x", "parent": "c", "side": "left""#,
             #""id": "b", "parent": "c", "side": "right""#],
            [boundaryJSON("g", ["a", "b"])]))
        #expect(map.boundaries.first?.topics == ["a", "b"])
        map.update(["c"]) { $0.structure = .right }
        #expect(map.boundaries.first?.topics == ["a", "x", "b"])
    }

    @Test func makingWholeLeavesAWholeMapEqualToItself() throws {
        let map = try read(mindMapExample)
        var again = map
        again.makeWhole()
        #expect(again == map)
    }

    // MARK: Folding, titles and fields

    @Test func onlyATopicWithSomethingUnderItFoldsAndNeverTheCentre() throws {
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
                                    #""id": "f", "x": 0, "y": 0"#, #""id": "f1", "parent": "f""#,
                                    #""id": "d", "parent": "c""#, #""id": "d1", "parent": "d""#,
                                    #""id": "sd", "parent": "d", "summary": ["d1"]"#]))
        map.setFolded(["c", "a", "a1", "f", "d", "ghost"], true)
        #expect(map.topic("c")?.folded == false)
        #expect(map.topic("a")?.folded == true)
        #expect(map.topic("a1")?.folded == false)
        #expect(map.topic("f")?.folded == true, "a floating topic may fold")
        #expect(map.topic("d")?.folded == true)
        map.setFolded(["a"], false)
        #expect(map.topic("a")?.folded == false)
    }

    @Test func foldAllFoldsEveryMainTopicThatHasChildrenAndUnfoldAllUnfoldsEveryTopic() throws {
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
                                    #""id": "a11", "parent": "a1""#, #""id": "b", "parent": "c""#,
                                    #""id": "f", "x": 0, "y": 0"#, #""id": "f1", "parent": "f""#]))
        map.foldAll()
        #expect(map.allTopics.filter { map.topic($0)?.folded == true } == ["a"])
        map.setFolded(["a1", "f"], true)
        map.unfoldAll()
        #expect(map.allTopics.allSatisfy { map.topic($0)?.folded == false })
    }

    @Test func aTitleIsSetOnATopicABoundaryOrARelationship() throws {
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#],
                                   [boundaryJSON("g", ["a"]), relationJSON("r", "a", "c")]))
        let words = MindMapDocument.inline("Words")
        map.setTitle("a", words)
        map.setTitle("g", words)
        map.setTitle("r", words)
        map.setTitle("ghost", words)
        #expect(map.topic("a")?.title == words)
        #expect(map.boundaries.first?.title == words)
        #expect(map.relations.first?.title == words)
    }

    @Test func updateNeverChangesIdParentOrSummaryAndSkipsWhatIsNoTopic() throws {
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "s", "parent": "c", "summary": ["a"]"#],
                                   [boundaryJSON("g", ["a"])]))
        map.update(["a", "s", "g", "ghost"]) { topic in
            topic.id = "z"
            topic.parent = nil
            topic.summary = ["s"]
            topic.color = .red
            topic.check = .todo
            topic.markers = ["⭐"]
        }
        #expect(map.topic("a")?.parent == "c")
        #expect(map.topic("a")?.summary == nil)
        #expect(map.topic("a")?.color == .red)
        #expect(map.topic("a")?.check == .todo)
        #expect(map.topic("s")?.summary == ["a"])
        #expect(map.topic("s")?.markers == ["⭐"])
        #expect(map.topic("z") == nil)
        #expect(map.topics.count == 3)
        #expect(MindMapDocument(json: map.json) == map)
    }

    // MARK: Copies

    /// A centre `c`, a main topic `a` with `a1` and `a2` under it, a summary
    /// and a boundary of those, and `b`; a relationship inside `a`, one
    /// from `a1` out to `b`, and a boundary round `a` and `b`.
    private static let copied = mapJSON(
        [#""id": "c", "structure": "right""#, #""id": "a", "parent": "c", "color": "teal", "side": "left""#,
         #""id": "a1", "parent": "a", "check": "todo""#, #""id": "a2", "parent": "a""#,
         #""id": "sa", "parent": "a", "summary": ["a1", "a2"]"#, #""id": "b", "parent": "c""#],
        [boundaryJSON("g1", ["a1", "a2"]), boundaryJSON("g2", ["a", "b"]),
         relationJSON("r1", "a1", "a2"), relationJSON("r2", "a1", "b")])

    @Test func aCopyTakesWhatLiesWhollyInsideIt() throws {
        let map = try read(Self.copied)
        let copy = map.fragment(of: ["a", "a2"])
        #expect(copy.rootID == "fragment")
        #expect(copy.topic("fragment")?.title == [])
        #expect(copy.children(of: "fragment") == ["a"])
        #expect(copy.allTopics == ["fragment", "a", "a1", "a2", "sa"])
        #expect(copy.boundaries.map(\.id) == ["g1"])
        #expect(copy.relations.map(\.id) == ["r1"])
        #expect(copy.topic("sa")?.summary == ["a1", "a2"])
        let a = try #require(copy.topic("a"))
        #expect(a.parent == "fragment")
        #expect(a.color == .teal, "a copy keeps its own fields")
        #expect(a.side == nil, "but not its side")
        #expect(copy.topic("a1")?.check == .todo)
    }

    @Test func aCopyOfOneEndOfARelationshipTakesNoRelationship() throws {
        let map = try read(Self.copied)
        let copy = map.fragment(of: ["a1"])
        #expect(copy.children(of: "fragment") == ["a1"])
        #expect(copy.relations.isEmpty)
        #expect(copy.boundaries.isEmpty)
        let summed = map.fragment(of: ["sa"])
        #expect(summed.topic("sa")?.summary == nil, "a copied summary's topic is an ordinary one")
    }

    @Test func aGraftGivesEveryTopicANewIdKeepsWhatTheRootsCarryAndReturnsThem() throws {
        let counter = Counter()
        var map = try read(Self.copied)
        let copy = map.fragment(of: ["a"])
        let ids = map.graft(copy, at: .child(of: "b", at: nil, side: nil), newID: counter.next)
        #expect(ids == ["n1"])
        #expect(map.children(of: "b") == ["n1"])
        #expect(map.children(of: "n1") == ["n2", "n3"])
        #expect(map.summaries(of: "n1") == ["n4"])
        #expect(map.topic("n4")?.summary == ["n2", "n3"])
        #expect(map.topic("n1")?.color == .teal)
        #expect(map.topic("n2")?.check == .todo)
        #expect(map.boundaries.map(\.id) == ["g1", "g2", "n5"])
        #expect(map.boundaries.last?.topics == ["n2", "n3"])
        #expect(map.relations.last == MapRelation(id: "n6", from: "n2", to: "n3"))
        #expect(map.children(of: "a") == ["a1", "a2"], "the original is as it was")

        let floated = map.graft(copy, at: .floating(CGPoint(x: 7, y: 8)), newID: counter.next)
        #expect(floated == ["n7"])
        #expect(map.topic("n7")?.position == CGPoint(x: 7, y: 8))
        #expect(map.floating == ["n7"])

        let before = map
        let nowhere = map.graft(copy, at: .child(of: "ghost", at: nil, side: nil), newID: counter.next)
        #expect(nowhere == [])
        #expect(map == before)
    }

    @Test func aGraftedRootThatBecomesAMainTopicOfAMapGetsASide() throws {
        let counter = Counter()
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c", "side": "right""#,
                                    #""id": "x", "parent": "a", "color": "red""#, #""id": "y", "parent": "a""#]))
        let copy = map.fragment(of: ["x", "y"])
        let ids = map.graft(copy, at: .child(of: "c", at: nil, side: nil), newID: counter.next)
        #expect(ids == ["n1", "n2"])
        #expect(map.topic("n1")?.side == .left, "both take the side with fewer, counted without them")
        #expect(map.topic("n2")?.side == .left)
        #expect(map.topic("n1")?.color == .red, "a grafted topic keeps its colour")
        #expect(map.topic("n2")?.color == .blue, "one with none gets a branch colour, as a main topic")
        let given = map.graft(copy, at: .child(of: "c", at: 0, side: .left), newID: counter.next)
        #expect(given.map { map.topic($0)?.side } == [.left, .left])
        #expect(map.children(of: "c").prefix(2) == ["n3", "n4"])
    }

    @Test func severalTopicsPutOnTheCentreInOneGoLandOnOneSide() throws {
        let counter = Counter()
        var map = try read(mapJSON([
            #""id": "c""#, #""id": "m", "parent": "c", "side": "right""#, #""id": "m2", "parent": "c", "side": "left""#,
            #""id": "m3", "parent": "c", "side": "right""#, #""id": "x", "parent": "m""#, #""id": "y", "parent": "m""#,
            #""id": "z", "parent": "m3""#,
        ]))
        // Right 2, left 1: both go left.
        let first = map.move(["x", "y"], to: .child(of: "c", at: nil, side: nil))
        #expect(first)
        #expect(map.side(of: "x") == .left)
        #expect(map.side(of: "y") == .left)
        // A main topic moved alone keeps its side.
        let alone = map.move(["m2"], to: .child(of: "c", at: 0, side: nil))
        #expect(alone)
        #expect(map.side(of: "m2") == .left)
        // Moved with another, it takes the batch's side: right 2 and left 2
        // without them, so right.
        let together = map.move(["m2", "z"], to: .child(of: "c", at: nil, side: nil))
        #expect(together)
        #expect(map.side(of: "m2") == .right)
        #expect(map.side(of: "z") == .right)
        // Right 4, left 2: a graft of two goes left.
        let ids = map.graft(map.fragment(of: ["x", "y"]), at: .child(of: "c", at: nil, side: nil), newID: counter.next)
        #expect(ids.count == 2)
        #expect(ids.map { map.side(of: $0) } == [.left, .left])
    }

    @Test func aSummaryAndABoundaryOfTwoMovedToTheCentreStillHoldBoth() throws {
        var map = try read(mapJSON(
            [#""id": "c""#, #""id": "p", "parent": "c", "side": "right""#, #""id": "a", "parent": "p""#,
             #""id": "b", "parent": "p""#, #""id": "s", "parent": "p", "summary": ["a", "b"]"#],
            [boundaryJSON("g", ["a", "b"])]))
        let moved = map.move(["a", "b"], to: .child(of: "c", at: nil, side: nil))
        #expect(moved)
        #expect(map.side(of: "a") == map.side(of: "b"))
        #expect(map.topic("s")?.parent == "c")
        #expect(map.topic("s")?.summary == ["a", "b"])
        #expect(map.boundaries == [MapBoundary(id: "g", topics: ["a", "b"])])
    }

    @Test func nothingFoldsTheCentreOrATopicWithNothingUnderIt() throws {
        var map = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
                                    #""id": "b", "parent": "c""#, #""id": "b1", "parent": "b""#, #""id": "d", "parent": "c""#]))
        map.update(["c", "a", "d"]) { $0.folded = true }
        #expect(map.topic("c")?.folded == false)
        #expect(map.topic("a")?.folded == true)
        #expect(map.topic("d")?.folded == false)

        // A folded topic left with nothing under it is unfolded.
        map.remove(["a1"])
        #expect(map.topic("a")?.folded == false)
        map.setFolded(["b"], true)
        let moved = map.move(["b1"], to: .child(of: "d", at: nil, side: nil))
        #expect(moved)
        #expect(map.topic("b")?.folded == false)

        // However the last thing goes: taken away keeping its children,
        // outdented, or a floating topic's only child taken away.
        var more = try read(mapJSON([
            #""id": "c", "structure": "right""#, #""id": "p", "parent": "c", "folded": true"#, #""id": "l", "parent": "p""#,
            #""id": "q", "parent": "c", "folded": true"#, #""id": "q1", "parent": "q""#,
            #""id": "f", "x": 0, "y": 0, "folded": true"#, #""id": "f1", "parent": "f""#,
        ]))
        more.removeKeepingChildren(["l"])
        #expect(more.topic("p")?.folded == false)
        more.outdent("q1")
        #expect(more.topic("q")?.folded == false)
        more.removeKeepingChildren(["f1"])
        #expect(more.topic("f")?.folded == false)
    }

    @Test func movingARunWithItsSummarysTopicSelectedKeepsTheSummary() throws {
        var map = try read(Self.row([#""id": "s", "parent": "c", "summary": ["a", "b"]"#, #""id": "s1", "parent": "s""#]))
        let moved = map.move(["a", "b", "s"], to: .child(of: "d", at: nil, side: nil))
        #expect(moved)
        #expect(map.children(of: "d") == ["a", "b"])
        #expect(map.summaries(of: "d") == ["s"])
        #expect(map.topic("s")?.summary == ["a", "b"])
        #expect(map.children(of: "s") == ["s1"])
    }

    @Test func aSummarysTopicMovedWithOnlySomeOfItsTopicsBecomesAnOrdinaryOne() throws {
        var map = try read(Self.row([#""id": "s", "parent": "c", "summary": ["a", "b"]"#]))
        let moved = map.move(["a", "s"], to: .child(of: "d", at: nil, side: nil))
        #expect(moved)
        #expect(map.topic("s")?.summary == nil)
        #expect(map.children(of: "d") == ["a", "s"])
    }

    @Test func aCopyOfAllThatASummarySumsUpTakesTheSummaryAndItsTopic() throws {
        let counter = Counter()
        var map = try read(mapJSON(
            [#""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#,
             #""id": "a2", "parent": "a""#, #""id": "a3", "parent": "a""#, #""id": "sa", "parent": "a", "summary": ["a1", "a2"]"#,
             #""id": "sa1", "parent": "sa""#, #""id": "b", "parent": "c""#]))
        let copy = map.fragment(of: ["a1", "a2"])
        #expect(copy.children(of: "fragment") == ["a1", "a2"])
        #expect(copy.summaries(of: "fragment") == ["sa"])
        #expect(copy.topic("sa")?.summary == ["a1", "a2"])
        #expect(copy.children(of: "sa") == ["sa1"])
        let selected = map.fragment(of: ["a1", "a2", "sa"])
        #expect(selected.children(of: "fragment") == ["a1", "a2"], "its topic selected with its run")
        #expect(selected.summaries(of: "fragment") == ["sa"])
        #expect(selected.topic("sa")?.summary == ["a1", "a2"])
        let some = map.fragment(of: ["a2", "a3"])
        #expect(some.summaries(of: "fragment") == [], "not when only some of its topics are copied")

        let ids = map.graft(copy, at: .child(of: "b", at: nil, side: nil), newID: counter.next)
        #expect(ids == ["n1", "n2"])
        #expect(map.summaries(of: "b") == ["n3"])
        #expect(map.topic("n3")?.summary == ["n1", "n2"])
        #expect(map.children(of: "n3") == ["n4"])
    }

    // MARK: Limits

    @Test func nothingGoesDeeperThanAHundred() throws {
        let counter = Counter()
        var chain = [#""id": "t0", "structure": "right""#]
        for index in 1...100 { chain.append(#""id": "t\#(index)", "parent": "t\#(index - 1)""#) }
        chain += [#""id": "u", "parent": "t99""#, #""id": "f", "x": 0, "y": 0"#, #""id": "f1", "parent": "f""#]
        var map = try read(mapJSON(chain))
        #expect(map.depth(of: "t100") == 100)
        let before = map

        let child = map.addChild(of: "t100", newID: counter.next)
        let parent = map.addParent(of: "t100", newID: counter.next)
        let moved = map.move(["f"], to: .child(of: "t99", at: nil, side: nil))
        map.indent("u")
        let grafted = map.graft(map.fragment(of: ["f"]), at: .child(of: "t99", at: nil, side: nil), newID: counter.next)
        #expect(child == nil)
        #expect(parent == nil)
        #expect(!moved)
        #expect(grafted == [])
        #expect(map == before)

        // At the limit itself it is allowed.
        let leaf = map.move(["f1"], to: .child(of: "t99", at: nil, side: nil))
        #expect(leaf)
        #expect(map.depth(of: "f1") == 100)
    }

    @Test func aSummaryThatWouldGoWithItsTopicsPastTheLimitStopsTheMove() throws {
        var chain = [#""id": "t0", "structure": "right""#]
        for index in 1...99 { chain.append(#""id": "t\#(index)", "parent": "t\#(index - 1)""#) }
        chain += [#""id": "f", "x": 0, "y": 0"#, #""id": "x", "parent": "f""#,
                  #""id": "sx", "parent": "f", "summary": ["x"]"#, #""id": "sx1", "parent": "sx""#]
        var map = try read(mapJSON(chain))
        let before = map
        // `x` alone would lie at 100, but the summary's own child at 101.
        let moved = map.move(["x"], to: .child(of: "t99", at: nil, side: nil))
        #expect(!moved)
        #expect(map == before)
    }

    // MARK: A group whose topics are all moved

    /// A centre `c` of one side with `a`, `b`, `c2` and `d` under it, and
    /// other nodes after.
    private static func row(_ extra: [String] = [], _ others: [String] = []) -> String {
        mapJSON([#""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#,
                 #""id": "c2", "parent": "c""#, #""id": "d", "parent": "c""#] + extra, others)
    }

    @Test func aBoundaryRoundOneTopicStaysWhenItIsShifted() throws {
        var map = try read(Self.row([], [boundaryJSON("g", ["b"])]))
        map.shift("b", by: 1)
        #expect(map.children(of: "c") == ["a", "c2", "b", "d"])
        #expect(map.boundaries == [MapBoundary(id: "g", topics: ["b"])])
        map.shift("b", by: -2)
        #expect(map.boundaries == [MapBoundary(id: "g", topics: ["b"])])
    }

    @Test func aBoundaryRoundOneTopicGoesWithItToAnotherParent() throws {
        var map = try read(Self.row([], [boundaryJSON("g", ["b"])]))
        let moved = map.move(["b"], to: .child(of: "d", at: nil, side: nil))
        #expect(moved)
        #expect(map.children(of: "d") == ["b"])
        #expect(map.boundaries == [MapBoundary(id: "g", topics: ["b"])])
    }

    @Test func aSummaryOfTwoGoesWithThemAndItsTopicIsReparented() throws {
        var map = try read(Self.row([#""id": "s", "parent": "c", "summary": ["a", "b"]"#, #""id": "s1", "parent": "s""#]))
        let moved = map.move(["a", "b"], to: .child(of: "d", at: nil, side: nil))
        #expect(moved)
        #expect(map.children(of: "c") == ["c2", "d"])
        #expect(map.summaries(of: "c") == [])
        #expect(map.children(of: "d") == ["a", "b"])
        #expect(map.summaries(of: "d") == ["s"])
        #expect(map.topic("s")?.parent == "d")
        #expect(map.topic("s")?.summary == ["a", "b"])
        #expect(map.children(of: "s") == ["s1"])
    }

    @Test func movingAllOfAGroupToFloatDropsTheBoundaryAndLeavesTheSummarysTopicBehindAsOrdinary() throws {
        var map = try read(Self.row([#""id": "s", "parent": "c", "summary": ["a", "b"]"#, #""id": "s1", "parent": "s""#],
                                    [boundaryJSON("g", ["a", "b"])]))
        let moved = map.move(["a", "b"], to: .floating(CGPoint(x: 10, y: 10)))
        #expect(moved)
        #expect(map.floating == ["a", "b"])
        #expect(map.boundaries.isEmpty)
        #expect(map.topic("s")?.summary == nil)
        #expect(map.topic("s")?.parent == "c")
        #expect(map.children(of: "c") == ["s", "c2", "d"])
        #expect(map.children(of: "s") == ["s1"])
    }

    @Test func movingOnlySomeOfAGroupStillTakesThemOutOfIt() throws {
        var map = try read(Self.row([#""id": "s", "parent": "c", "summary": ["a", "b", "c2"]"#],
                                    [boundaryJSON("g", ["a", "b", "c2"])]))
        let moved = map.move(["a", "b"], to: .child(of: "d", at: nil, side: nil))
        #expect(moved)
        #expect(map.boundaries == [MapBoundary(id: "g", topics: ["c2"])])
        #expect(map.topic("s")?.summary == ["c2"])
        #expect(map.topic("s")?.parent == "c")
    }

    @Test func indentingTheOnlyTopicOfABoundaryKeepsItsBoundary() throws {
        var map = try read(Self.row([], [boundaryJSON("g", ["b"])]))
        map.indent("b")
        #expect(map.children(of: "a") == ["b"])
        #expect(map.boundaries == [MapBoundary(id: "g", topics: ["b"])])
    }

    // MARK: A topic of another reading of the map

    @Test func aTopicJustMadeInOneReadingIsMadeAgainInAnother() throws {
        // A map on two sides, so that a main topic has a side and a colour.
        let json = mapJSON([
            #""id": "c""#, #""id": "a", "parent": "c""#, #""id": "a1", "parent": "a""#, #""id": "a2", "parent": "a""#,
            #""id": "b", "parent": "c""#, #""id": "d", "parent": "c""#, #""id": "f", "x": 300, "y": 200"#,
        ])
        let base = try read(json)
        // Each way a topic is made, in one reading of the map.
        let ways: [(String, (inout MindMapDocument) -> String?)] = [
            ("a child", { $0.addChild(of: "a", newID: { "new" }) }),
            ("a sibling above", { $0.addSibling(of: "a1", above: true, newID: { "new" }) }),
            ("a main topic", { $0.addSibling(of: "b", newID: { "new" }) }),
            ("a floating topic", { $0.addFloating(at: CGPoint(x: 40, y: 400), newID: { "new" }) }),
            ("a sibling of a floating topic", { $0.addSibling(of: "f", newID: { "new" }) }),
            ("a parent over a topic", { $0.addParent(of: "a2", newID: { "new" }) }),
            ("a summary", { $0.addSummary(of: ["a1", "a2"], newID: { "new" }) }),
        ]
        for (name, make) in ways {
            var mine = base
            let made = make(&mine)
            #expect(made == "new", "\(name)")
            // A checkbox and a colour alone are nothing, and go with it.
            mine.update(["new"]) { $0.check = .todo; $0.color = .teal }

            // Another reading that is the same map: with the topic made
            // again in it, it is this one, to the last attribute.
            var same = base
            let adopted = same.adopt("new", from: mine)
            #expect(adopted, "\(name)")
            #expect(same == mine, "\(name): where it was, with what it carries")
            #expect(MindMapDocument(json: same.json) == same, "\(name): and the map is whole")

            // Another reading that was changed elsewhere meanwhile: the
            // topic is made in it where it was, and the change stays.
            var theirs = base
            theirs.update(["d"]) { $0.color = .pink }
            theirs.addChild(of: "b", newID: { "elsewhere" })
            let carried = theirs.adopt("new", from: mine)
            #expect(carried, "\(name)")
            #expect(theirs.topics["new"]?.parent == mine.topics["new"]?.parent, "\(name)")
            #expect(theirs.topics["new"]?.summary == mine.topics["new"]?.summary, "\(name)")
            #expect(theirs.childOrder["new"] == mine.childOrder["new"], "\(name)")
            #expect(theirs.topics["new"]?.check == .todo && theirs.topics["new"]?.color == .teal, "\(name)")
            #expect(theirs.topics["d"]?.color == .pink && theirs.topics["elsewhere"] != nil, "\(name): what was changed elsewhere stays")
            if let parent = mine.topics["new"]?.parent {
                #expect(theirs.children(of: parent).firstIndex(of: "new") == mine.children(of: parent).firstIndex(of: "new"), "\(name)")
            } else {
                #expect(theirs.topics["new"]?.position == mine.topics["new"]?.position, "\(name)")
            }
            #expect(MindMapDocument(json: theirs.json) == theirs, "\(name): and the map is whole")
        }

        // Its place gone from the other reading, it is not made there, and
        // nothing of that reading is changed.
        var mine = base
        mine.addChild(of: "a1", newID: { "new" })
        var gone = base
        gone.remove(["a"])
        let before = gone
        let adopted = gone.adopt("new", from: mine)
        #expect(!adopted && gone == before)
        // Nor a second time, where it already is.
        var twice = mine
        let again = twice.adopt("new", from: mine)
        #expect(!again && twice == mine)
    }

    @Test func aWideBranchIsMovedAndCopiedQuickly() throws {
        let counter = Counter()
        var topics = [#""id": "c", "structure": "right""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#]
        for index in 0..<10_000 { topics.append(#""id": "t\#(index)", "parent": "a""#) }
        var map = try read(mapJSON(topics))
        let all = Set(map.children(of: "a"))
        let moved = map.move(all, to: .child(of: "b", at: nil, side: nil))
        #expect(moved)
        #expect(map.children(of: "b").count == 10_000)
        #expect(map.children(of: "b").first == "t0")
        #expect(map.children(of: "b").last == "t9999")
        let copy = map.fragment(of: all)
        let ids = map.graft(copy, at: .child(of: "a", at: nil, side: nil), newID: counter.next)
        #expect(ids.count == 10_000)
        #expect(map.children(of: "a") == ids)
    }

    // MARK: Every edit

    @Test func everyEditLeavesTheMapWhole() throws {
        for seed in UInt64(1)...30 {
            var random = SplitMix64(state: seed)
            let counter = Counter()
            var map = try #require(MindMapDocument(json: mindMapExample))
            // Reading keeps `folded` as written, so a topic stored folded
            // with nothing under it is let be.
            let storedFolded = Set(map.topics.values.filter(\.folded).map(\.id))
            for step in 0..<40 {
                let edit = Self.randomEdit(&map, &random, counter)
                let back = MindMapDocument(json: map.json)
                #expect(back == map, "seed \(seed), step \(step): \(edit)")
                if back != map { return }
                #expect(map.topic(map.rootID)?.folded == false, "seed \(seed), step \(step): \(edit): the centre is folded")
                let foldedLeaves = map.topics.values.filter { topic in
                    topic.folded && (map.childOrder[topic.id] ?? []).isEmpty && !storedFolded.contains(topic.id)
                }
                #expect(foldedLeaves.isEmpty, "seed \(seed), step \(step): \(edit): folded with nothing under it")
            }
        }
    }

    /// Something done to a map, chosen at random among every edit, with
    /// ids that are sometimes wrong. Returns what it did.
    private static func randomEdit(_ map: inout MindMapDocument, _ random: inout SplitMix64, _ counter: Counter) -> String {
        let names = map.allTopics + map.boundaries.map(\.id) + map.relations.map(\.id) + ["ghost"]
        func any() -> String { names.randomElement(using: &random) ?? "ghost" }
        func some() -> Set<String> {
            if Int.random(in: 0..<8, using: &random) == 0 { return [] }
            var set: Set<String> = [any()]
            for _ in 0..<Int.random(in: 0...3, using: &random) { set.insert(any()) }
            return set
        }
        func side() -> MapSide? { [MapSide.left, .right, nil].randomElement(using: &random) ?? nil }
        func point() -> CGPoint {
            let values: [CGFloat] = [0, 0.3, -48, 1e9, 12.25]
            return CGPoint(x: values.randomElement(using: &random) ?? 0, y: values.randomElement(using: &random) ?? 0)
        }
        /// A place, sometimes inside what is moved.
        func place(for ids: Set<String>) -> MapPlace {
            if Int.random(in: 0..<6, using: &random) == 0 { return .floating(point()) }
            var parent = any()
            if Bool.random(using: &random), let inside = ids.flatMap({ map.descendants(of: $0) }).randomElement(using: &random) {
                parent = inside
            }
            let at: Int? = Bool.random(using: &random) ? nil : Int.random(in: -1...5, using: &random)
            return .child(of: parent, at: at, side: side())
        }

        switch Int.random(in: 0..<23, using: &random) {
        case 0, 1:
            let parent = any()
            map.addChild(of: parent, at: Bool.random(using: &random) ? nil : Int.random(in: 0...4, using: &random),
                         side: side(), newID: counter.next)
            return "addChild \(parent)"
        case 2, 3:
            let id = any()
            map.addSibling(of: id, above: Bool.random(using: &random), newID: counter.next)
            return "addSibling \(id)"
        case 4:
            let id = any()
            map.addParent(of: id, newID: counter.next)
            return "addParent \(id)"
        case 5:
            map.addFloating(at: point(), newID: counter.next)
            return "addFloating"
        case 6:
            let ids = some()
            map.remove(ids)
            return "remove \(ids.sorted())"
        case 7:
            let ids = some()
            map.removeKeepingChildren(ids)
            return "removeKeepingChildren \(ids.sorted())"
        case 8, 9:
            let ids = some()
            let to = place(for: ids)
            let roots = Set(map.roots(of: ids.subtracting([map.rootID])))
            let wholly = map.boundaries.filter { !$0.topics.isEmpty && $0.topics.allSatisfy(roots.contains) }
            let summed = map.topics.values.filter { topic in
                guard let names = topic.summary, !names.isEmpty, !roots.contains(topic.id) else { return false }
                return names.allSatisfy(roots.contains)
            }
            let moved = map.move(ids, to: to)
            if moved, case .child = to {
                for boundary in wholly {
                    let after = map.boundaries.first { $0.id == boundary.id }
                    #expect(after.map { Set(boundary.topics).isSubset(of: $0.topics) } == true,
                            "a boundary goes with its topics when all of them are moved")
                }
                for summary in summed {
                    let after = map.topic(summary.id)?.summary
                    #expect(after.map { Set(summary.summary ?? []).isSubset(of: $0) } == true,
                            "a summary goes with its topics when all of them are moved")
                }
            }
            return "move \(ids.sorted()) to \(to)"
        case 10:
            let id = any()
            let step = [-2, -1, 1, 2].randomElement(using: &random) ?? 1
            map.shift(id, by: step)
            return "shift \(id) \(step)"
        case 11:
            let id = any()
            map.indent(id)
            return "indent \(id)"
        case 12:
            let id = any()
            map.outdent(id)
            return "outdent \(id)"
        case 13:
            let ids = some()
            let folded = Bool.random(using: &random)
            map.setFolded(ids, folded)
            return "setFolded \(ids.sorted()) \(folded)"
        case 14:
            if Bool.random(using: &random) { map.foldAll() } else { map.unfoldAll() }
            return "fold or unfold all"
        case 15:
            let id = any()
            map.setTitle(id, MindMapDocument.inline("t\nx"))
            return "setTitle \(id)"
        case 16:
            let ids = some()
            let structure = MapStructure.allCases.randomElement(using: &random)
            let newSide = side()
            let where_ = point()
            let folded = Bool.random(using: &random)
            map.update(ids) { topic in
                topic.id = "stolen"
                topic.parent = "ghost"
                topic.summary = ["ghost"]
                topic.structure = structure
                topic.side = newSide
                topic.position = where_
                topic.folded = folded
                topic.labels = ["one", "", "one", "two\nlines"]
                topic.href = ""
                topic.color = .pink
            }
            return "update \(ids.sorted())"
        case 17:
            let from = any(), to = any()
            map.addRelation(from: from, to: to, newID: counter.next)
            return "addRelation \(from) \(to)"
        case 18:
            let ids = some()
            map.addBoundary(around: ids, newID: counter.next)
            return "addBoundary \(ids.sorted())"
        case 19:
            let ids = some()
            map.addSummary(of: ids, newID: counter.next)
            return "addSummary \(ids.sorted())"
        case 22:
            // Two new topics with a boundary and a summary of both, put on
            // the centre in one go: the groups still hold both.
            let parent = any()
            guard let x = map.addChild(of: parent, newID: counter.next),
                let y = map.addChild(of: parent, newID: counter.next)
            else { return "group under \(parent): no room" }
            let boundary = map.addBoundary(around: [x, y], newID: counter.next)
            let summary = map.addSummary(of: [x, y], newID: counter.next)
            let at: Int? = Bool.random(using: &random) ? nil : Int.random(in: -1...3, using: &random)
            let moved = map.move([x, y], to: .child(of: map.rootID, at: at, side: nil))
            if moved, let boundary {
                let held = map.boundaries.first { $0.id == boundary }?.topics ?? []
                #expect(Set([x, y]).isSubset(of: held), "the boundary still holds both")
            }
            if moved, let summary {
                #expect(Set([x, y]).isSubset(of: map.topic(summary)?.summary ?? []), "the summary still sums up both")
            }
            return "group under \(parent) moved to the centre"
        default:
            let ids = some()
            let copy = map.fragment(of: ids)
            let to = place(for: [])
            map.graft(copy, at: to, newID: counter.next)
            return "graft \(ids.sorted()) at \(to)"
        }
    }
}
