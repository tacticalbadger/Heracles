import CoreGraphics
import Foundation
import Testing

@testable import HeraclesApp

/// The map in the design's "In the library", with a paragraph for its note.
let mindMapExample = """
    {"type": "doc", "content": [
      {"type": "mindMap",   "attrs": {"theme": "classic"}},
      {"type": "mindTopic", "attrs": {"id": "a", "structure": "map"},
       "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Trip"}]}]},
      {"type": "mindTopic", "attrs": {"id": "b", "parent": "a", "side": "right", "color": "blue"},
       "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Friday"}]},
                   {"type": "mindLabel", "content": [{"type": "text", "text": "booked"}]},
                   {"type": "image", "attrs": {"src": "heracles-image://local/ferry.png", "alt": null, "title": null}},
                   {"type": "mindNote", "content": [
                     {"type": "paragraph", "attrs": {"blockId": "p1"}, "content": [{"type": "text", "text": "Ferry 07:40"}]}]}]},
      {"type": "mindTopic", "attrs": {"id": "c", "parent": "b", "check": "done", "markers": ["⭐"],
                                      "href": "https://example.com/car", "folded": true},
       "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Book the car"}]}]},
      {"type": "mindTopic", "attrs": {"id": "s", "parent": "a", "summary": ["b"]},
       "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Before we go"}]}]},
      {"type": "mindTopic", "attrs": {"id": "f", "x": 320, "y": -140},
       "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Ideas"}]}]},
      {"type": "mindBoundary", "attrs": {"id": "g", "topics": ["b"], "color": "gray"},
       "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Booked"}]}]},
      {"type": "mindRelation", "attrs": {"id": "r", "from": "c", "to": "f"},
       "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "depends on"}]}]}
    ]}
    """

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

/// The topics' ids in the order a document holds them.
private func writtenTopicIDs(_ json: String) -> [String] {
    let content = JSONValue(text: json)?["content"]?.arrayValue ?? []
    return content.filter { $0["type"]?.stringValue == "mindTopic" }.compactMap { $0["attrs"]?["id"]?.stringValue }
}

private func read(_ json: String, _ counter: Counter = Counter()) throws -> MindMapDocument {
    let map = try #require(MindMapDocument(json: json, newID: counter.next))
    #expect(MindMapDocument(json: map.json) == map, "a map read and written comes back equal")
    return map
}

struct MindMapDocumentTests {
    @Test func aNewMapIsOneCentre() {
        let counter = Counter()
        let map = MindMapDocument(newID: counter.next)
        #expect(map.json == #"{"content":[{"attrs":{"id":"n1"},"type":"mindTopic"}],"type":"doc"}"#)
        #expect(map.rootID == "n1")
        #expect(map.floating.isEmpty)
        #expect(map.look == .classic)
        #expect(MindMapDocument(json: map.json) == map)
        let id = MindMapDocument.randomID()
        #expect(id == id.lowercased())
        #expect(id != MindMapDocument.randomID())
    }

    @Test func theSpecsExampleIsReadAndWrittenBackTheSame() throws {
        let map = try read(mindMapExample)
        // The look `classic` is the default, which is not written.
        var expected = try #require(JSONValue(text: mindMapExample)?.objectValue)
        let content = try #require(expected["content"]?.arrayValue)
        expected["content"] = .array(Array(content.dropFirst()))
        #expect(JSONValue(text: map.json) == .object(expected))

        // With another look the whole document comes back as it was.
        let inked = mindMapExample.replacingOccurrences(of: #""theme": "classic""#, with: #""theme": "ink""#)
        let ink = try read(inked)
        #expect(ink.look == .ink)
        #expect(JSONValue(text: ink.json) == JSONValue(text: inked))

        #expect(map.rootID == "a")
        #expect(map.floating == ["f"])
        let b = try #require(map.topic("b"))
        #expect(b.parent == "a")
        #expect(b.side == .right)
        #expect(b.color == .blue)
        #expect(b.labels == ["booked"])
        #expect(b.image?["attrs"]?["src"]?.stringValue == "heracles-image://local/ferry.png")
        #expect(b.note.count == 1)
        let c = try #require(map.topic("c"))
        #expect(c.check == .done)
        #expect(c.markers == ["⭐"])
        #expect(c.href == "https://example.com/car")
        #expect(c.folded)
        #expect(map.topic("s")?.summary == ["b"])
        #expect(map.topic("f")?.position == CGPoint(x: 320, y: -140))
        #expect(map.topic("a")?.structure == .map)
        #expect(map.boundaries == [MapBoundary(id: "g", topics: ["b"], title: MindMapDocument.inline("Booked"), color: .gray)])
        #expect(map.relations == [MapRelation(id: "r", from: "c", to: "f", title: MindMapDocument.inline("depends on"))])
    }

    @Test func childrenAreInDocumentOrderWhateverOrderTheirParentsCome() throws {
        let map = try read(mapJSON([#""id": "c""#, #""id": "x", "parent": "a""#, #""id": "a", "parent": "c""#,
                                    #""id": "y", "parent": "a""#, #""id": "z", "parent": "c""#]))
        #expect(map.children(of: "c") == ["a", "z"])
        #expect(map.children(of: "a") == ["x", "y"])
        #expect(map.topic("x")?.parent == "a")
    }

    @Test func aTopicIsWrittenBeforeItsChildren() throws {
        let map = try read(mapJSON([#""id": "c""#, #""id": "x", "parent": "a""#, #""id": "a", "parent": "c""#,
                                    #""id": "y", "parent": "a""#, #""id": "z", "parent": "c""#]))
        #expect(writtenTopicIDs(map.json) == ["c", "a", "x", "y", "z"])
    }

    @Test func whatIsNotKnownIsKept() throws {
        let json = """
            {"type": "doc", "content": [
              {"type": "mindFuture", "attrs": {"id": "u", "glow": 2}},
              {"type": "mindMap", "attrs": {"orbit": "slow"}},
              {"type": "mindTopic", "attrs": {"id": "c", "glow": true},
               "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Centre"}]},
                           {"type": "mindExtra", "attrs": {"level": 3}}]}
            ]}
            """
        let map = try read(json)
        let written = try #require(JSONValue(text: map.json)?["content"]?.arrayValue)
        #expect(written.count == 3)
        #expect(written.first?["type"]?.stringValue == "mindMap")
        #expect(written.first?["attrs"] == .object(["orbit": .string("slow")]), "the classic look is not written")
        #expect(written.last == JSONValue(text: #"{"type": "mindFuture", "attrs": {"id": "u", "glow": 2}}"#))
        let centre = written[1]
        #expect(centre["attrs"] == .object(["id": .string("c"), "glow": .bool(true)]))
        let children = try #require(centre["content"]?.arrayValue)
        #expect(children.map { $0["type"]?.stringValue } == ["mindTitle", "mindExtra"])
        #expect(children[1] == JSONValue(text: #"{"type": "mindExtra", "attrs": {"level": 3}}"#))
    }

    @Test func aMapWrittenBySomethingElseIsMadeWhole() throws {
        // No topic without a parent: a centre is made, and what hangs from
        // nothing hangs from it.
        let orphans = try read(mapJSON([#""id": "a", "parent": "zz""#, #""id": "b", "parent": "a""#]))
        #expect(orphans.rootID == "n1")
        #expect(orphans.children(of: "n1") == ["a"])
        #expect(orphans.children(of: "a") == ["b"])
        #expect(orphans.topic("n1")?.title == [])

        // A topic with no parent that is not the centre floats, and a summary
        // with no parent is an ordinary floating topic.
        let floats = try read(mapJSON([#""id": "s", "summary": ["c"]"#, #""id": "c""#, #""id": "f", "x": 4, "y": 5"#]))
        #expect(floats.rootID == "c")
        #expect(floats.floating == ["s", "f"])
        #expect(floats.topic("s")?.summary == nil)
        #expect(floats.topic("s")?.position == nil)
        #expect(floats.topic("f")?.position == CGPoint(x: 4, y: 5))

        // A parent that is not there.
        let ghost = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "ghost""#]))
        #expect(ghost.topic("a")?.parent == "c")
        #expect(ghost.children(of: "c") == ["a"])

        // A ring: its first topic hangs from the centre, the others keep
        // their parents. A topic that is its own parent hangs from the centre.
        let ring = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "b""#, #""id": "b", "parent": "a""#,
                                     #""id": "d", "parent": "d""#]))
        #expect(ring.topic("a")?.parent == "c")
        #expect(ring.topic("b")?.parent == "a")
        #expect(ring.topic("d")?.parent == "c")
        #expect(ring.children(of: "c") == ["a", "d"])

        // Two things with one id, or one with none: the later one is renamed.
        let twice = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "a", "parent": "c""#]))
        #expect(twice.children(of: "c") == ["a", "n1"])
        let nameless = try read(mapJSON([#""id": "c""#, #""parent": "c""#]))
        #expect(nameless.children(of: "c") == ["n1"])
        let relationTwice = try read(mapJSON(
            [#""id": "c""#, #""id": "a", "parent": "c""#],
            [#"{"type": "mindRelation", "attrs": {"id": "a", "from": "a", "to": "c"}}"#]))
        #expect(relationTwice.relations.map(\.id) == ["n1"])

        // A topic more than 100 deep hangs from its ancestor at depth 99,
        // after that ancestor's own children, in order.
        var chain = [#""id": "t0""#]
        for index in 1...102 { chain.append(#""id": "t\#(index)", "parent": "t\#(index - 1)""#) }
        let deep = try read(mapJSON(chain))
        #expect(deep.depth(of: "t100") == 100)
        #expect(deep.children(of: "t99") == ["t100", "t101", "t102"])
        #expect(deep.topic("t102")?.parent == "t99")

        // A boundary keeps the siblings on the side of the first it names
        // that is there, and takes in those between them.
        let sides = [#""id": "c""#, #""id": "a", "parent": "c", "side": "left""#, #""id": "b", "parent": "c", "side": "right""#,
                     #""id": "b2", "parent": "c", "side": "right""#, #""id": "a2", "parent": "c", "side": "left""#,
                     #""id": "b3", "parent": "c", "side": "right""#, #""id": "x", "parent": "a""#]
        let framed = try read(mapJSON(sides, [
            #"{"type": "mindBoundary", "attrs": {"id": "g1", "topics": ["ghost", "b", "x", "b3", "a"], "color": "teal"}}"#,
            #"{"type": "mindBoundary", "attrs": {"id": "g2", "topics": ["ghost", "c"]}}"#,
            #"{"type": "mindBoundary", "attrs": {"id": "g3", "topics": ["x"], "color": "nonsense"}}"#,
        ]))
        #expect(framed.boundaries == [
            MapBoundary(id: "g1", topics: ["b", "b2", "b3"], color: .teal),
            MapBoundary(id: "g3", topics: ["x"], color: .gray),
        ])

        // A summary keeps the children of its own parent on the side of the
        // first of them; with none left it is an ordinary topic, where it was.
        let summed = try read(mapJSON(sides + [
            #""id": "s", "parent": "c", "summary": ["x", "b3", "a", "b"]"#,
            #""id": "s2", "parent": "a", "summary": ["b"]"#,
            #""id": "s3", "parent": "c", "summary": ["s"]"#,
        ]))
        #expect(summed.topic("s")?.summary == ["b", "b2", "b3"])
        #expect(summed.topic("s2")?.summary == nil)
        #expect(summed.topic("s2")?.parent == "a")
        #expect(summed.children(of: "a") == ["x", "s2"])
        #expect(summed.topic("s3")?.summary == nil, "a summary's topic is no sibling to sum up")
        #expect(summed.summaries(of: "c") == ["s"])

        // A relationship with an end that is not there, or both ends one
        // topic, is gone.
        let related = try read(mapJSON([#""id": "c""#, #""id": "a", "parent": "c""#], [
            #"{"type": "mindRelation", "attrs": {"id": "r1", "from": "a", "to": "ghost"}}"#,
            #"{"type": "mindRelation", "attrs": {"id": "r2", "from": "a", "to": "a"}}"#,
            #"{"type": "mindRelation", "attrs": {"id": "r3", "from": "a", "to": "c"}}"#,
        ]))
        #expect(related.relations.map(\.id) == ["r3"])
    }

    @Test func aChainFiveThousandDeepIsReadWithoutACrash() throws {
        var chain = [#""id": "t0""#]
        for index in 1..<5000 { chain.append(#""id": "t\#(index)", "parent": "t\#(index - 1)""#) }
        let map = try read(mapJSON(chain))
        #expect(map.allTopics.count == 5000)
        let deepest = map.allTopics.map { map.depth(of: $0) }.max()
        #expect(deepest == 100)
        #expect(map.children(of: "t99").count == 4900)
    }

    @Test func numbersAreHeldWithinReach() throws {
        let map = try read(mapJSON([#""id": "c""#, #""id": "f", "x": 1e300, "y": "ten""#,
                                    #""id": "g", "x": -1e300, "y": 0.3"#]))
        #expect(map.topic("f")?.position == CGPoint(x: 10_000_000, y: 0))
        #expect(map.topic("g")?.position == CGPoint(x: -10_000_000, y: 0.5))
        #expect(MindMapDocument(json: #"{"type": "doc", "content": [{"type": "mindTopic", "attrs": {"id": "c", "x": NaN}}]}"#) == nil)
        #expect(MindMapDocument(json: #"{"type": "paragraph"}"#) == nil)
        #expect(MindMapDocument(json: "not json") == nil)
        let empty = try read(#"{"type": "doc"}"#)
        #expect(empty.allTopics.count == 1)
    }

    @Test func theTreeAnswers() throws {
        let json = mapJSON([
            #""id": "c", "color": "red""#,
            #""id": "a", "parent": "c", "side": "left", "color": "blue", "structure": "right""#,
            #""id": "b", "parent": "c""#,
            #""id": "d", "parent": "c""#,
            #""id": "a1", "parent": "a", "structure": "org""#,
            #""id": "a2", "parent": "a", "folded": true"#,
            #""id": "a21", "parent": "a2""#,
            #""id": "s", "parent": "c", "summary": ["b", "d"]"#,
            #""id": "f", "x": 10, "y": 20"#,
            #""id": "f1", "parent": "f""#,
        ])
        var map = try read(json)
        map.topics["b"]?.title = [JSONValue.object(["type": .string("text"), "text": .string("Fri")]),
                                  .object(["type": .string("hardBreak")]),
                                  .object(["type": .string("text"), "text": .string("day")])]
        #expect(MindMapDocument(json: map.json) == map)

        #expect(map.topic("a1")?.id == "a1")
        #expect(map.topic("nobody") == nil)
        #expect(map.children(of: "c") == ["a", "b", "d"])
        #expect(map.children(of: "a") == ["a1", "a2"])
        #expect(map.children(of: "a21") == [])
        #expect(map.summaries(of: "c") == ["s"])
        #expect(map.summaries(of: "a") == [])
        #expect(map.ancestors(of: "a21") == ["a2", "a", "c"])
        #expect(map.ancestors(of: "f1") == ["f"])
        #expect(map.ancestors(of: "c") == [])
        #expect(map.depth(of: "a21") == 3)
        #expect(map.depth(of: "c") == 0)
        #expect(map.depth(of: "f") == 0)
        #expect(map.depth(of: "f1") == 1)
        #expect(map.descendants(of: "c") == ["a", "a1", "a2", "a21", "b", "d", "s"])
        #expect(map.descendants(of: "a") == ["a1", "a2", "a21"])
        #expect(map.descendants(of: "f") == ["f1"])
        #expect(map.isVisible("a2"))
        #expect(!map.isVisible("a21"))
        #expect(map.isVisible("c"))
        #expect(map.roots(of: ["a21", "a", "f1", "b"]) == ["a", "b", "f1"])
        #expect(map.allTopics == ["c", "a", "a1", "a2", "a21", "b", "d", "s", "f", "f1"])
        #expect(map.floating == ["f"])
        #expect(map.plainTitle(of: "b") == "Fri day")
        #expect(map.plainTitle(of: "d") == "")
        #expect(map.isMain("a"))
        #expect(map.isMain("s"))
        #expect(!map.isMain("a1"))
        #expect(!map.isMain("c"))
        #expect(!map.isMain("f1"))
        // `a` is on the left by its own; `b` goes right while the right has
        // no more than the left; so does `d`. A summary is on its run's side.
        #expect(map.side(of: "a") == .left)
        #expect(map.side(of: "b") == .right)
        #expect(map.side(of: "d") == .right)
        #expect(map.side(of: "s") == .right)
        #expect(map.side(of: "a1") == nil)
        #expect(map.side(of: "c") == nil)
        #expect(map.side(of: "f") == nil)
        #expect(map.run(of: "b") == ["b", "d"])
        #expect(map.run(of: "a") == ["a"])
        #expect(map.run(of: "a1") == ["a1", "a2"])
        #expect(map.run(of: "f1") == ["f1"])
        #expect(map.run(of: "c") == ["c"])
        #expect(map.structure(of: "c") == .map)
        #expect(map.structure(of: "a") == .right)
        #expect(map.structure(of: "a1") == .org)
        #expect(map.structure(of: "a21") == .right)
        #expect(map.structure(of: "b") == .map)
        #expect(map.structure(of: "f") == .right)
        #expect(map.structure(of: "f1") == .right)
        #expect(map.color(of: "c") == .red)
        #expect(map.color(of: "a") == .blue)
        #expect(map.color(of: "a21") == .blue)
        #expect(map.color(of: "b") == .red)
        #expect(map.color(of: "f1") == nil)

        // With the centre on one side, no child has a side and a run is all
        // of its parent's children.
        var right = map
        right.topics["c"]?.structure = .right
        #expect(right.side(of: "a") == nil)
        #expect(right.run(of: "b") == ["a", "b", "d"])

        #expect(MindMapDocument.plainText(MindMapDocument.inline("one\ntwo")) == "one two")
        #expect(MindMapDocument.inline("") == [])
        #expect(MindMapDocument.inline("a\n") == [.object(["type": .string("text"), "text": .string("a")]),
                                                  .object(["type": .string("hardBreak")])])
    }

    @Test func makingWholeAfterAChangeDropsWhatIsGone() throws {
        let json = mapJSON(
            [#""id": "c""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c""#, #""id": "s", "parent": "c", "summary": ["b"]"#],
            [#"{"type": "mindBoundary", "attrs": {"id": "g", "topics": ["b"]}}"#,
             #"{"type": "mindRelation", "attrs": {"id": "r", "from": "a", "to": "b"}}"#])
        var map = try read(json)
        map.topics["b"] = nil
        map.childOrder["c"] = ["a", "s"]
        map.makeWhole()
        #expect(map.relations.isEmpty)
        #expect(map.boundaries.isEmpty)
        #expect(map.topic("s")?.summary == nil, "a summary with none left stops being one")
        #expect(map.children(of: "c") == ["a", "s"])
        #expect(MindMapDocument(json: map.json) == map)
    }

    @Test func aWideMapWithManySummariesIsMadeWholeQuickly() throws {
        var topics = [#""id": "c""#]
        for index in 0..<10_000 { topics.append(#""id": "t\#(index)", "parent": "c""#) }
        var summed = topics
        for index in 0..<10_000 { summed.append(#""id": "s\#(index)", "parent": "c", "summary": ["t\#(index)"]"#) }
        let map = try read(mapJSON(summed))
        #expect(map.children(of: "c").count == 10_000)
        #expect(map.summaries(of: "c").count == 10_000)
        #expect(map.topic("s0")?.summary == ["t0"])
        #expect(map.topic("s9999")?.summary == ["t9999"])

        let boundaries = (0..<10_000).map { #"{"type": "mindBoundary", "attrs": {"id": "g\#($0)", "topics": ["t\#($0)"]}}"# }
        let framed = try read(mapJSON(topics, boundaries))
        #expect(framed.boundaries.count == 10_000)
        #expect(framed.boundaries.first?.topics == ["t0"])
        #expect(framed.boundaries.last?.topics == ["t9999"])
    }

    @Test func mainSidesAnswersForEveryMainTopicAtOnce() throws {
        let map = try read(mapJSON([
            #""id": "c""#, #""id": "a", "parent": "c""#, #""id": "b", "parent": "c", "side": "right""#,
            #""id": "d", "parent": "c""#, #""id": "e", "parent": "c", "side": "left""#,
            #""id": "g", "parent": "c""#, #""id": "a1", "parent": "a""#, #""id": "f", "x": 0, "y": 0"#,
        ]))
        let sides = map.mainSides
        #expect(sides == ["a": .right, "b": .right, "d": .left, "e": .left, "g": .right])
        for id in map.allTopics { #expect(sides[id] == map.side(of: id), "\(id)") }

        var oneSided = map
        oneSided.topics["c"]?.structure = .org
        #expect(oneSided.mainSides.isEmpty)
    }
}
