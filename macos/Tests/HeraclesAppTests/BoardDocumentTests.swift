import CoreGraphics
import Foundation
import Testing

@testable import HeraclesApp

/// A board with one of each kind of thing, as the design writes it.
let boardExample = """
    {"type": "doc", "content": [
      {"type": "boardShape", "attrs": {"id": "s1", "x": 40, "y": 40, "width": 520, "height": 300,
                                       "shape": "rectangle", "color": "blue"}},
      {"type": "boardCard", "attrs": {"id": "c1", "x": 80, "y": 90, "width": 320, "height": 0, "color": null},
       "content": [
         {"type": "heading", "attrs": {"blockId": "h1", "level": 2}, "content": [{"type": "text", "text": "Friday"}]},
         {"type": "paragraph", "attrs": {"blockId": "p1"}, "content": [{"type": "text", "text": "Book the ferry"}]}]},
      {"type": "boardCard", "attrs": {"id": "c2", "x": 430, "y": 90, "width": 200, "height": 200, "color": "yellow", "group": "g1"},
       "content": [{"type": "paragraph", "attrs": {"blockId": "p2"}, "content": [{"type": "text", "text": "Ferry 07:40"}]}]},
      {"type": "boardLink", "attrs": {"id": "l1", "x": 80, "y": 420, "width": 260, "noteId": "note-1"}},
      {"type": "boardArrow", "attrs": {"id": "a1", "from": {"item": "c1"}, "to": {"x": 700, "y": 300.5},
                                       "ends": "end", "color": "gray"}},
      {"type": "boardInk", "attrs": {"id": "i1", "points": [10, 10, 14, 12.5, 19, 16], "width": 3, "color": "red"}}
    ]}
    """

struct BoardDocumentTests {
    @Test func theSpecsExampleIsReadAndWrittenBackTheSame() throws {
        let board = try #require(BoardDocument(json: boardExample))
        #expect(board.items.map(\.id) == ["s1", "c1", "c2", "l1", "a1", "i1"], "back to front, as written")

        #expect(board.items[0].kind == .shape(frame: CGRect(x: 40, y: 40, width: 520, height: 300), shape: .rectangle, color: .blue))
        guard case .card(let frame, let color, let blocks) = board.items[1].kind else {
            Issue.record("the second thing is a card")
            return
        }
        #expect(frame == CGRect(x: 80, y: 90, width: 320, height: 0))
        #expect(color == nil)
        #expect(blocks.count == 2)
        #expect(blocks[0]["type"]?.stringValue == "heading")
        guard case .card(_, let sticky, _) = board.items[2].kind else {
            Issue.record("the third thing is a card")
            return
        }
        #expect(sticky == .yellow)
        #expect(board.items[2].group == "g1")
        #expect(board.items[1].group == nil)
        #expect(board.items[3].kind == .link(origin: CGPoint(x: 80, y: 420), width: 260, noteID: "note-1"))
        #expect(board.items[4].kind == .arrow(from: .item("c1"), to: .point(CGPoint(x: 700, y: 300.5)), heads: .end, color: .gray))
        #expect(board.items[5].kind == .ink(points: [CGPoint(x: 10, y: 10), CGPoint(x: 14, y: 12.5), CGPoint(x: 19, y: 16)], width: 3, color: .red))

        #expect(JSONValue(text: board.json) == JSONValue(text: boardExample))
        #expect(BoardDocument(json: board.json) == board)
        #expect(board.item("a1")?.id == "a1")
        #expect(board.item("nobody") == nil)
    }

    @Test func anEmptyDocumentAndAPagesDocumentReadAsABoardWithNothingOnIt() throws {
        // What the core makes a new whiteboard with.
        let empty = try #require(BoardDocument(json: #"{"type":"doc"}"#))
        #expect(empty.items.isEmpty)
        #expect(JSONValue(text: empty.json) == JSONValue(text: #"{"type":"doc"}"#))
        #expect(BoardDocument().json == empty.json)

        // A paragraph at the top is nothing this version puts on a board.
        let page = #"{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"stray"}]}]}"#
        let board = try #require(BoardDocument(json: page))
        #expect(board.items.count == 1)
        guard case .unknown = board.items[0].kind else {
            Issue.record("a node that is not the board's is kept as it is")
            return
        }
        #expect(JSONValue(text: board.json) == JSONValue(text: page))
    }

    @Test func whatIsNotADocumentIsNotABoard() {
        for text in ["nonsense", "[]", #"{"type":"page"}"#, "", "null", #"{"content":[]}"#] {
            #expect(BoardDocument(json: text) == nil, "\(text)")
        }
    }

    @Test func numbersAreWrittenInHalves() throws {
        var board = BoardDocument()
        board.items = [
            BoardItem(id: "s", kind: .shape(frame: CGRect(x: 10.26, y: -3.74, width: 99.9, height: 50), shape: .ellipse, color: .teal)),
            BoardItem(id: "i", kind: .ink(points: [CGPoint(x: 0.1, y: 0.3), CGPoint(x: 1.76, y: 2)], width: 3, color: .pink)),
        ]
        let written = try #require(JSONValue(text: board.json))
        let shape = written["content"]?.arrayValue?[0]["attrs"]
        #expect(shape?["x"] == .number(10.5))
        #expect(shape?["y"] == .number(-3.5))
        #expect(shape?["width"] == .number(100))
        #expect(written["content"]?.arrayValue?[1]["attrs"]?["points"] == .array([.number(0), .number(0.5), .number(2), .number(2)]))
        #expect(board.json.contains(#""width":100,"#) || board.json.contains(#""width":100}"#), "a whole number has no fraction: \(board.json)")
    }

    @Test func aBoardWrittenBySomethingElseIsOpenedWithoutHarm() throws {
        let odd = """
            {"type": "doc", "content": [
              {"type": "boardFrame", "attrs": {"id": "f1", "title": "from a later version"}, "content": [{"type": "paragraph"}]},
              {"type": "boardArrow", "attrs": {"id": "a1", "from": {"item": "nobody"}, "to": {"x": 5}}},
              {"type": "boardCard", "attrs": {"id": "c1", "x": 1e300, "y": null, "color": "mauve"}},
              {"type": "boardCard", "attrs": {"id": "c1", "x": 0, "y": 0, "width": 12}},
              {"type": "boardInk", "attrs": {"id": "i1", "points": [1, 2, 3, 4, 5], "color": "mauve", "width": -4}},
              {"type": "boardShape", "attrs": {"shape": "star", "width": 3, "height": 2}},
              {"type": "boardLink", "attrs": {"id": "l1"}},
              {"type": "boardCard"},
              "a string where a node should be"
            ]}
            """
        var made = 0
        let board = try #require(BoardDocument(json: odd) {
            made += 1
            return "new\(made)"
        })
        #expect(board.items.count == 9, "nothing is dropped")
        guard case .unknown = board.items[0].kind, case .unknown = board.items[8].kind else {
            Issue.record("what is not known is kept")
            return
        }
        // An end that names nothing is kept as written: where it is drawn is not the document's to say.
        #expect(board.items[1].kind == .arrow(from: .item("nobody"), to: .point(CGPoint(x: 5, y: 0)), heads: .end, color: .gray))
        #expect(board.items[2].kind == .card(frame: CGRect(x: 10_000_000, y: 0, width: 40, height: 0), color: nil, blocks: []))
        #expect(board.items[3].id == "new1", "a second thing with an id already used gets one of its own")
        #expect(board.items[3].kind == .card(frame: CGRect(x: 0, y: 0, width: 40, height: 0), color: nil, blocks: []))
        #expect(board.items[4].kind == .ink(points: [CGPoint(x: 1, y: 2), CGPoint(x: 3, y: 4)], width: 0.5, color: .gray))
        #expect(board.items[5].kind == .shape(frame: CGRect(x: 0, y: 0, width: 40, height: 40), shape: .rectangle, color: .gray))
        #expect(board.items[5].id == "new2", "and a thing with no id")
        #expect(board.items[6].kind == .link(origin: .zero, width: 260, noteID: ""))
        #expect(Set(board.items.map(\.id)).count == 9)

        // Written and read again, it is the same board, with the unknown as it was.
        // (What is not known and has no id is named afresh each time it is
        // read: there is nowhere in it to write a name.)
        let again = try #require(BoardDocument(json: board.json))
        #expect(again.items.dropLast() == board.items.dropLast())
        #expect(again.items.last?.kind == board.items.last?.kind)
        let written = try #require(JSONValue(text: board.json)?["content"]?.arrayValue)
        #expect(written[0] == JSONValue(text: #"{"type":"boardFrame","attrs":{"id":"f1","title":"from a later version"},"content":[{"type":"paragraph"}]}"#))
        #expect(written[8] == .string("a string where a node should be"))
    }

    @Test func aCardsBlocksGoToAnEditorAndComeBack() throws {
        let board = try #require(BoardDocument(json: boardExample))
        guard case .card(_, _, let blocks) = board.items[1].kind else { return }
        let forEditor = BoardDocument.cardDocument(blocks)
        #expect(JSONValue(text: forEditor)?["type"]?.stringValue == "doc")
        #expect(BoardDocument.blocks(ofCardDocument: forEditor) == blocks)
        // An editor reads it as the blocks they are.
        var ids = BlockIDs.sequential()
        let document = try #require(EditorDocument(json: forEditor, ids: &ids))
        #expect(document.blocks.map(\.text.string) == ["Friday", "Book the ferry"])
        #expect(BoardDocument.blocks(ofCardDocument: #"{"type":"doc"}"#).isEmpty)
        #expect(BoardDocument.blocks(ofCardDocument: "nonsense").isEmpty)
        #expect(JSONValue(text: BoardDocument.cardDocument([]))?["content"] == .array([]))
    }
}
