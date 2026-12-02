import Foundation
import Testing

@testable import HeraclesApp

/// The tree as text: a leaf is its tabs with the active one starred, a
/// split is its children in brackets, `h` side by side or `v` stacked.
private func shape(_ node: PaneNode) -> String {
    switch node {
    case .leaf(let leaf):
        let tabs = leaf.tabs.map { $0 == leaf.activeTab ? "\($0)*" : $0 }
        return "(\(tabs.joined(separator: " ")))"
    case .split(let split):
        return "\(split.axis == .horizontal ? "h" : "v")[\(split.children.map(shape).joined(separator: " "))]"
    }
}

private func ratios(_ node: PaneNode) -> [Double] {
    if case .split(let split) = node { split.ratios } else { [] }
}

private func near(_ one: [Double], _ other: [Double]) -> Bool {
    one.count == other.count && zip(one, other).allSatisfy { abs($0 - $1) < 0.000_001 }
}

/// Three panes, each with the note it is named for: `h[(a*) h[(b*) (c*)]]`.
private func threeInARow() -> (tree: PaneTree, a: String, b: String, c: String) {
    var tree = PaneTree()
    tree.open("a")
    let a = tree.focusedLeafID
    let b = tree.split(a, .right, opening: "b")
    let c = tree.split(b, .right, opening: "c")
    return (tree, a, b, c)
}

/// Two side by side over one: `v[h[(a*) (b*)] (c*)]`. `row` is the split
/// that holds the two.
private func twoOverOne() -> (tree: PaneTree, a: String, b: String, c: String, row: String) {
    let made = threeInARow()
    var tree = made.tree
    tree.drop(.pane(leafID: made.c), at: .beside(nodeID: tree.root.id, side: .down))
    guard case .split(let root) = tree.root else { return (tree, made.a, made.b, made.c, "") }
    return (tree, made.a, made.b, made.c, root.children[0].id)
}

struct PaneDropTests {
    @Test func aPaneGoesAcrossTheBottomOfTwoSideBySide() {
        // `#expect` cannot hold a call that changes the tree it is made on.
        var taken: Bool
        let made = threeInARow()
        var tree = made.tree
        let c = made.c
        #expect(shape(tree.root) == "h[(a*) h[(b*) (c*)]]")

        taken = tree.drop(.pane(leafID: c), at: .beside(nodeID: tree.root.id, side: .down))
        #expect(taken)
        #expect(shape(tree.root) == "v[h[(a*) (b*)] (c*)]")
        #expect(near(ratios(tree.root), [0.5, 0.5]))
        #expect(tree.focusedLeafID == c, "what was dragged has the focus")
        #expect(tree.leaf(c)?.tabs == ["c"], "and is the pane it was")
    }

    @Test func aPaneBesideAPaneInARowJoinsTheRow() {
        // `#expect` cannot hold a call that changes the tree it is made on.
        var taken: Bool
        var tree = PaneTree()
        tree.open("a")
        let a = tree.focusedLeafID
        let b = tree.split(a, .right, opening: "b")
        let c = tree.split(b, .down, opening: "c")
        #expect(shape(tree.root) == "h[(a*) v[(b*) (c*)]]")

        taken = tree.drop(.pane(leafID: c), at: .beside(nodeID: a, side: .left))
        #expect(taken)
        #expect(shape(tree.root) == "h[(c*) (a*) (b*)]")
        #expect(near(ratios(tree.root), [0.25, 0.25, 0.5]), "it takes half of the pane it went beside")
    }

    @Test func aPaneBesideAPaneAcrossTheRowMakesASplit() {
        // `#expect` cannot hold a call that changes the tree it is made on.
        var taken: Bool
        var tree = PaneTree()
        tree.open("a")
        let a = tree.focusedLeafID
        let b = tree.split(a, .right, opening: "b")
        let c = tree.split(b, .down, opening: "c")
        tree.drop(.pane(leafID: c), at: .beside(nodeID: a, side: .left))

        taken = tree.drop(.pane(leafID: b), at: .beside(nodeID: a, side: .down))
        #expect(taken)
        #expect(shape(tree.root) == "h[(c*) v[(a*) (b*)]]")
        #expect(near(ratios(tree.root), [0.5, 0.5]), "the room it left is shared out")

        taken = tree.drop(.pane(leafID: c), at: .beside(nodeID: a, side: .up))
        #expect(taken)
        #expect(shape(tree.root) == "v[(c*) (a*) (b*)]", "a row left with one thing in it is that thing")
    }

    @Test func aPaneMovedAlongItsOwnRowKeepsEveryPanesRoom() {
        // `var taken` is not needed: only the shares are looked at.
        var tree = PaneTree()
        tree.open("a")
        let a = tree.focusedLeafID
        let b = tree.split(a, .right, opening: "b")
        tree.open("c", in: b)
        tree.drop(.tab(leafID: b, noteID: "c"), at: .beside(nodeID: b, side: .right))
        #expect(shape(tree.root) == "h[(a*) (b*) (c*)]")
        let c = tree.focusedLeafID
        tree.setRatios(tree.root.id, [0.2, 0.3, 0.5])

        tree.drop(.pane(leafID: a), at: .beside(nodeID: c, side: .right))
        #expect(shape(tree.root) == "h[(b*) (c*) (a*)]")
        #expect(near(ratios(tree.root), [0.3, 0.5, 0.2]), "it changed places, and nothing changed size")

        tree.drop(.pane(leafID: c), at: .beside(nodeID: b, side: .left))
        #expect(shape(tree.root) == "h[(c*) (b*) (a*)]")
        #expect(near(ratios(tree.root), [0.5, 0.3, 0.2]))

        // Out of the row, the room it had is shared out as before.
        tree.drop(.pane(leafID: a), at: .beside(nodeID: b, side: .down))
        #expect(shape(tree.root) == "h[(c*) v[(b*) (a*)]]")
        #expect(near(ratios(tree.root), [0.625, 0.375]))
    }

    @Test func aPaneDroppedInAPaneJoinsItsTabs() {
        // `#expect` cannot hold a call that changes the tree it is made on.
        var taken: Bool
        func twoPanes(_ first: [String], _ second: [String]) -> (PaneTree, String, String) {
            var tree = PaneTree()
            for note in first { tree.open(note) }
            let one = tree.focusedLeafID
            tree.activate(first[0], in: one)
            let two = tree.split(one, .right, opening: second[0])
            for note in second.dropFirst() { tree.open(note, in: two) }
            return (tree, one, two)
        }

        var (tree, one, two) = twoPanes(["a", "x"], ["b", "y"])
        #expect(shape(tree.root) == "h[(a* x) (b y*)]")
        taken = tree.drop(.pane(leafID: two), at: .tabs(leafID: one, index: nil))
        #expect(taken)
        #expect(shape(tree.root) == "(a x b y*)")
        #expect(tree.focusedLeafID == one)

        (tree, one, two) = twoPanes(["a", "x"], ["b", "y"])
        taken = tree.drop(.pane(leafID: two), at: .tabs(leafID: one, index: 1))
        #expect(taken)
        #expect(shape(tree.root) == "(a b y* x)")

        (tree, one, two) = twoPanes(["a", "x"], ["x", "b"])
        taken = tree.drop(.pane(leafID: two), at: .tabs(leafID: one, index: nil))
        #expect(taken)
        #expect(shape(tree.root) == "(a x b*)", "a note both had is there once")
    }

    @Test func aTabBesideAPaneGetsAPaneOfItsOwn() {
        // `#expect` cannot hold a call that changes the tree it is made on.
        var taken: Bool
        var tree = PaneTree()
        tree.open("a")
        tree.open("b")
        let pane = tree.focusedLeafID

        taken = tree.drop(.tab(leafID: pane, noteID: "b"), at: .beside(nodeID: pane, side: .right))
        #expect(taken)
        #expect(shape(tree.root) == "h[(a*) (b*)]")
        #expect(tree.focusedLeafID != pane)
        #expect(tree.activeNoteID == "b", "the new pane has the focus")
    }

    @Test func aTabThatWasItsPanesLastClosesThePane() {
        // `#expect` cannot hold a call that changes the tree it is made on.
        var taken: Bool
        var tree = PaneTree()
        tree.open("a")
        let first = tree.focusedLeafID
        let second = tree.split(first, .right, opening: "b")

        taken = tree.drop(.tab(leafID: second, noteID: "b"), at: .beside(nodeID: first, side: .up))
        #expect(taken)
        #expect(shape(tree.root) == "v[(b*) (a*)]")
        #expect(tree.leaf(second) == nil)
        #expect(tree.activeNoteID == "b")
    }

    @Test func aTabAmongTabsIsMovedAsBefore() {
        // `#expect` cannot hold a call that changes the tree it is made on.
        var taken: Bool
        var tree = PaneTree()
        for note in ["a", "b", "c"] { tree.open(note) }
        let first = tree.focusedLeafID
        let second = tree.split(first, .right, opening: "x")

        taken = tree.drop(.tab(leafID: first, noteID: "c"), at: .tabs(leafID: first, index: 0))
        #expect(taken)
        #expect(shape(tree.root) == "h[(c* a b) (x*)]")
        taken = tree.drop(.tab(leafID: first, noteID: "a"), at: .tabs(leafID: second, index: nil))
        #expect(taken)
        #expect(shape(tree.root) == "h[(c* b) (x a*)]")
        #expect(tree.focusedLeafID == second)
    }

    @Test func aPaneBesideAGroupThatHoldsIt() {
        // `#expect` cannot hold a call that changes the tree it is made on.
        var taken: Bool
        let made = twoOverOne()
        var tree = made.tree
        #expect(shape(tree.root) == "v[h[(a*) (b*)] (c*)]")
        taken = tree.drop(.pane(leafID: made.b), at: .beside(nodeID: made.row, side: .left))
        #expect(taken)
        #expect(shape(tree.root) == "v[h[(b*) (a*)] (c*)]")

        // The split it is put beside is gone once it has left it.
        tree = PaneTree()
        tree.open("a")
        let a = tree.focusedLeafID
        tree.split(a, .right, opening: "b")
        taken = tree.drop(.pane(leafID: a), at: .beside(nodeID: tree.root.id, side: .down))
        #expect(taken)
        #expect(shape(tree.root) == "v[(b*) (a*)]")
        #expect(tree.leaf(a)?.tabs == ["a"])
    }

    @Test func whatWouldChangeNothingIsRefused() {
        var tree = PaneTree()
        tree.open("a")
        let a = tree.focusedLeafID

        func refused(_ drag: PaneDrag, at place: PaneDropPlace, _ why: Comment) {
            let before = tree
            #expect(!tree.accepts(drag, at: place), why)
            // `#expect` cannot hold a call that changes the tree it is made on.
            let taken = tree.drop(drag, at: place)
            #expect(!taken, why)
            #expect(tree == before, why)
        }

        refused(.pane(leafID: a), at: .beside(nodeID: a, side: .left), "the only pane, beside itself")
        refused(.tab(leafID: a, noteID: "a"), at: .beside(nodeID: a, side: .right), "a pane's only tab, beside its pane")
        refused(.tab(leafID: a, noteID: "a"), at: .tabs(leafID: a, index: 0), "a tab where it is")

        let b = tree.split(a, .right, opening: "b")
        for side in [SplitTarget.left, .right, .up, .down] {
            refused(.pane(leafID: a), at: .beside(nodeID: a, side: side), "a pane beside itself")
        }
        refused(.pane(leafID: a), at: .tabs(leafID: a, index: nil), "a pane in itself")
        refused(.pane(leafID: a), at: .beside(nodeID: b, side: .left), "a pane where it already is")
        refused(.pane(leafID: b), at: .beside(nodeID: tree.root.id, side: .right), "the last of a row, at the row's end")
    }

    @Test func aDropThatNamesWhatIsNotThereIsRefused() {
        // `#expect` cannot hold a call that changes the tree it is made on.
        var taken: Bool
        let made = threeInARow()
        var tree = made.tree
        let a = made.a
        let before = tree
        let drops: [(PaneDrag, PaneDropPlace)] = [
            (.pane(leafID: "gone"), .beside(nodeID: a, side: .left)),
            (.pane(leafID: "gone"), .tabs(leafID: a, index: nil)),
            (.pane(leafID: a), .beside(nodeID: "gone", side: .left)),
            (.pane(leafID: a), .tabs(leafID: "gone", index: nil)),
            (.tab(leafID: a, noteID: "gone"), .beside(nodeID: a, side: .down)),
            (.tab(leafID: "gone", noteID: "a"), .beside(nodeID: a, side: .down)),
            (.tab(leafID: a, noteID: "a"), .beside(nodeID: "gone", side: .down)),
            (.tab(leafID: a, noteID: "a"), .tabs(leafID: "gone", index: nil)),
        ]
        for (drag, place) in drops {
            #expect(!tree.accepts(drag, at: place))
            taken = tree.drop(drag, at: place)
            #expect(!taken)
            #expect(tree == before, "nothing is lost to a drop that cannot be")
        }
    }

    @Test func theGroupsAPaneIsAtTheEdgeOf() {
        let (tree, a, b, c, row) = twoOverOne()
        let root = tree.root.id
        #expect(tree.groups(around: a, on: .down) == [a, row], "below the two side by side")
        #expect(tree.groups(around: a, on: .left) == [a, root], "the row runs that way: its end is the pane's own")
        #expect(tree.groups(around: a, on: .up) == [a, row])
        #expect(tree.groups(around: a, on: .right) == [a], "b is in the way")
        #expect(tree.groups(around: b, on: .left) == [b])
        #expect(tree.groups(around: b, on: .right) == [b, root])
        #expect(tree.groups(around: c, on: .down) == [c])
        #expect(tree.groups(around: c, on: .up) == [c], "the two are in the way")
        #expect(tree.groups(around: c, on: .right) == [c, root])
        #expect(tree.groups(around: "gone", on: .left) == [])

        let alone = PaneTree()
        for side in [SplitTarget.left, .right, .up, .down] {
            #expect(alone.groups(around: alone.focusedLeafID, on: side) == [alone.focusedLeafID])
        }
    }

    @Test func aDividerNeverLeavesAPaneLessThanNothing() {
        #expect(near(PaneSplit.resized([0.5, 0.5], divider: 0, by: 0.6), [0.88, 0.12]))
        #expect(near(PaneSplit.resized([0.5, 0.5], divider: 0, by: -0.6), [0.12, 0.88]))
        #expect(near(PaneSplit.resized([0.5, 0.5], divider: 0, by: 0.1), [0.6, 0.4]))
        #expect(near(PaneSplit.resized([0.2, 0.3, 0.5], divider: 1, by: 0.1), [0.2, 0.4, 0.4]), "the rest keep theirs")

        let nine = Array(repeating: 1.0 / 9, count: 9)
        for moved in [0.5, -0.5] {
            let after = PaneSplit.resized(nine, divider: 3, by: moved)
            #expect(after.allSatisfy { $0 > 0.01 }, "nine in a row each have less than the usual least")
            #expect(near([after[3] + after[4]], [2.0 / 9]))
            #expect(near(Array(after[..<3]) + Array(after[5...]), Array(repeating: 1.0 / 9, count: 7)))
        }

        #expect(PaneSplit.resized([0.5, 0.5], divider: 1, by: 0.2) == [0.5, 0.5], "there is no divider after the last")
        #expect(PaneSplit.resized([0.5, 0.5], divider: -1, by: 0.2) == [0.5, 0.5])
    }

    @Test func aLayoutSavedBy052IsRead() throws {
        let saved = """
            {"root":{"split":{"_0":{"id":"s","axis":"horizontal","children":[{"leaf":{"_0":{"id":"l1","tabs":["a"],"activeTab":"a"}}},\
            {"leaf":{"_0":{"id":"l2","tabs":["b"],"activeTab":"b"}}}],"ratios":[0.5,0.5]}}},"focusedLeafID":"l2"}
            """
        let tree = try JSONDecoder().decode(PaneTree.self, from: Data(saved.utf8))
        #expect(shape(tree.root) == "h[(a*) (b*)]")
        #expect(tree.focusedLeafID == "l2")

        var moved = tree
        moved.drop(.pane(leafID: "l2"), at: .beside(nodeID: "l1", side: .up))
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(moved)) as? [String: Any]
        #expect(written?.keys.sorted() == ["focusedLeafID", "root"], "a layout is saved as it was")
        let root = (written?["root"] as? [String: Any])?["split"] as? [String: Any]
        #expect((root?["_0"] as? [String: Any])?.keys.sorted() == ["axis", "children", "id", "ratios"])
    }

    @Test func aDragIsCarriedAsText() {
        #expect(PaneDrag(text: PaneDrag.pane(leafID: "l").text) == .pane(leafID: "l"))
        let tab = PaneDrag.tab(leafID: "l", noteID: "n")
        #expect(tab.text == TabDrag(leafID: "l", noteID: "n").text)
        #expect(PaneDrag(text: tab.text) == tab)
        #expect(tab.leafID == "l")
        #expect(PaneDrag(text: "some text") == nil)
        #expect(PaneDrag(text: "heracles-pane:") == nil, "a pane has a name")
        #expect(PaneDrag(text: CardDrag(taskID: "t").text) == nil, "a card is not a pane")
    }
}
