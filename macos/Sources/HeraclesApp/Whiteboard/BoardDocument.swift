import CoreGraphics
import Foundation

/// The colours a thing on a board can have. Each is drawn in the Mac's own
/// colour of that name, so it follows light and dark.
enum BoardColor: String, CaseIterable, Sendable {
    case gray, red, orange, yellow, green, teal, blue, purple, pink
}

enum BoardShape: String, CaseIterable, Sendable {
    case rectangle, ellipse, diamond
}

/// Which ends of an arrow have a head.
enum BoardHeads: String, Sendable {
    case end, both, none
}

/// One end of an arrow: on a thing, which it then follows, or at a point.
enum BoardEnd: Equatable, Sendable {
    case item(String)
    case point(CGPoint)
}

/// One thing on a board.
struct BoardItem: Equatable, Identifiable, Sendable {
    var id: String
    /// The group it is in, if it is in one.
    var group: String?
    var kind: Kind

    init(id: String, group: String? = nil, kind: Kind) {
        self.id = id
        self.group = group
        self.kind = kind
    }

    enum Kind: Equatable, Sendable {
        /// A card of note content. The frame's height is the least the card
        /// may be, and 0 for a card as tall as its text: a card is never
        /// shorter than its text. A sticky note is a card with a colour.
        case card(frame: CGRect, color: BoardColor?, blocks: [JSONValue])
        /// A note of the library, shown as its icon and name.
        case link(origin: CGPoint, width: CGFloat, noteID: String)
        case shape(frame: CGRect, shape: BoardShape, color: BoardColor)
        case arrow(from: BoardEnd, to: BoardEnd, heads: BoardHeads, color: BoardColor)
        /// A stroke of the pen.
        case ink(points: [CGPoint], width: CGFloat, color: BoardColor)
        /// Something this version does not know, kept as it was written.
        case unknown(JSONValue)
    }
}

/// What is on a whiteboard, back to front.
///
/// It is stored as a document like a page's, whose top-level nodes are the
/// things on the board. The core keeps nodes it does not know, so saving,
/// search and copying are the ones every note has.
struct BoardDocument: Equatable, Sendable {
    /// Back to front. There is no other record of what is in front of what.
    var items: [BoardItem]

    init(items: [BoardItem] = []) {
        self.items = items
    }

    func item(_ id: String) -> BoardItem? {
        items.first { $0.id == id }
    }

    // MARK: Measures

    /// The least a card, a link or a shape is wide, and a shape tall.
    static let leastSide: CGFloat = 40
    static let linkWidth: CGFloat = 260
    static let strokeWidth: CGFloat = 3
    /// No number on a board is further from its origin than this. A number
    /// past it is something else's mistake, and is pulled back.
    private static let farthest: Double = 10_000_000

    // MARK: Reading

    /// Read a stored document. `nil` when the text is not a document at
    /// all. Whatever in it is not a thing this version knows is kept, in
    /// its place in the order. `newID` makes an id for a thing that has
    /// none, or has one another thing already took.
    init?(json: String, newID: () -> String = { UUID().uuidString.lowercased() }) {
        guard let root = JSONValue(text: json), root["type"]?.stringValue == "doc" else { return nil }
        var seen = Set<String>()
        items = (root["content"]?.arrayValue ?? []).map { node in
            let attrs = node["attrs"]
            var id = attrs?["id"]?.stringValue ?? ""
            let kind = Self.kind(of: node)
            if case .unknown = kind {
                // Not ours to name. It still needs a name of its own here.
                if id.isEmpty || seen.contains(id) { id = newID() }
            } else if id.isEmpty || seen.contains(id) {
                id = newID()
            }
            seen.insert(id)
            let group = attrs?["group"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
            return BoardItem(id: id, group: kind.isUnknown ? nil : group, kind: kind)
        }
    }

    private static func kind(of node: JSONValue) -> BoardItem.Kind {
        let attrs = node["attrs"]
        func number(_ name: String) -> CGFloat { Self.number(attrs?[name]) }
        func color() -> BoardColor? { attrs?["color"]?.stringValue.flatMap(BoardColor.init(rawValue:)) }
        func frame(leastHeight: CGFloat) -> CGRect {
            CGRect(
                x: number("x"), y: number("y"), width: max(number("width"), leastSide),
                height: max(number("height"), leastHeight))
        }
        switch node["type"]?.stringValue {
        case "boardCard":
            return .card(frame: frame(leastHeight: 0), color: color(), blocks: node["content"]?.arrayValue ?? [])
        case "boardLink":
            let width = attrs?["width"] == nil ? linkWidth : max(number("width"), leastSide)
            return .link(origin: CGPoint(x: number("x"), y: number("y")), width: width, noteID: attrs?["noteId"]?.stringValue ?? "")
        case "boardShape":
            let shape = attrs?["shape"]?.stringValue.flatMap(BoardShape.init(rawValue:)) ?? .rectangle
            return .shape(frame: frame(leastHeight: leastSide), shape: shape, color: color() ?? .gray)
        case "boardArrow":
            let heads = attrs?["ends"]?.stringValue.flatMap(BoardHeads.init(rawValue:)) ?? .end
            return .arrow(from: end(attrs?["from"]), to: end(attrs?["to"]), heads: heads, color: color() ?? .gray)
        case "boardInk":
            let numbers = (attrs?["points"]?.arrayValue ?? []).map { Self.number($0) }
            let points = stride(from: 0, to: numbers.count - 1, by: 2).map { CGPoint(x: numbers[$0], y: numbers[$0 + 1]) }
            let width = attrs?["width"] == nil ? strokeWidth : min(max(number("width"), 0.5), 40)
            return .ink(points: points, width: width, color: color() ?? .gray)
        default:
            return .unknown(node)
        }
    }

    private static func end(_ value: JSONValue?) -> BoardEnd {
        if let id = value?["item"]?.stringValue, !id.isEmpty { return .item(id) }
        return .point(CGPoint(x: number(value?["x"]), y: number(value?["y"])))
    }

    /// A number as written, or 0 for what is no number, held within reach.
    private static func number(_ value: JSONValue?) -> CGFloat {
        guard let number = value?.doubleValue, number.isFinite else { return 0 }
        return CGFloat(min(max(number, -farthest), farthest))
    }

    // MARK: Writing

    /// The document to store.
    var json: String {
        var root: [String: JSONValue] = ["type": .string("doc")]
        if !items.isEmpty { root["content"] = .array(items.map(Self.node)) }
        return JSONValue.object(root).text
    }

    private static func node(_ item: BoardItem) -> JSONValue {
        var attrs: [String: JSONValue] = ["id": .string(item.id)]
        if let group = item.group { attrs["group"] = .string(group) }
        var node: [String: JSONValue] = [:]
        func put(_ frame: CGRect) {
            attrs["x"] = half(frame.minX)
            attrs["y"] = half(frame.minY)
            attrs["width"] = half(frame.width)
            attrs["height"] = half(frame.height)
        }
        switch item.kind {
        case .card(let frame, let color, let blocks):
            node["type"] = .string("boardCard")
            put(frame)
            attrs["color"] = color.map { .string($0.rawValue) } ?? .null
            if !blocks.isEmpty { node["content"] = .array(blocks) }
        case .link(let origin, let width, let noteID):
            node["type"] = .string("boardLink")
            attrs["x"] = half(origin.x)
            attrs["y"] = half(origin.y)
            attrs["width"] = half(width)
            attrs["noteId"] = .string(noteID)
        case .shape(let frame, let shape, let color):
            node["type"] = .string("boardShape")
            put(frame)
            attrs["shape"] = .string(shape.rawValue)
            attrs["color"] = .string(color.rawValue)
        case .arrow(let from, let to, let heads, let color):
            node["type"] = .string("boardArrow")
            attrs["from"] = end(from)
            attrs["to"] = end(to)
            attrs["ends"] = .string(heads.rawValue)
            attrs["color"] = .string(color.rawValue)
        case .ink(let points, let width, let color):
            node["type"] = .string("boardInk")
            attrs["points"] = .array(points.flatMap { [half($0.x), half($0.y)] })
            attrs["width"] = half(width)
            attrs["color"] = .string(color.rawValue)
        case .unknown(let value):
            return value
        }
        node["attrs"] = .object(attrs)
        return .object(node)
    }

    private static func end(_ end: BoardEnd) -> JSONValue {
        switch end {
        case .item(let id): .object(["item": .string(id)])
        case .point(let point): .object(["x": half(point.x), "y": half(point.y)])
        }
    }

    /// A number rounded to a half point, which is finer than a screen shows.
    private static func half(_ value: CGFloat) -> JSONValue {
        .number((Double(value) * 2).rounded() / 2)
    }

    // MARK: A card's blocks, for its editor

    /// A card's blocks as the document its editor loads.
    static func cardDocument(_ blocks: [JSONValue]) -> String {
        JSONValue.object(["type": .string("doc"), "content": .array(blocks)]).text
    }

    /// The blocks in a document a card's editor wrote. An editor always
    /// holds at least one paragraph, so a card with nothing in it comes
    /// back as one empty paragraph: that is a card with no blocks.
    static func blocks(ofCardDocument json: String) -> [JSONValue] {
        let blocks = JSONValue(text: json)?["content"]?.arrayValue ?? []
        if blocks.count == 1, blocks[0]["type"]?.stringValue == "paragraph", (blocks[0]["content"]?.arrayValue ?? []).isEmpty {
            return []
        }
        return blocks
    }
}

extension BoardItem.Kind {
    var isUnknown: Bool {
        if case .unknown = self { return true }
        return false
    }

    var isArrow: Bool {
        if case .arrow = self { return true }
        return false
    }

    var isCard: Bool {
        if case .card = self { return true }
        return false
    }

    /// The colour of a card. `nil` for a card with none, and for what is
    /// not a card.
    var cardColor: BoardColor? {
        if case .card(_, let color, _) = self { return color }
        return nil
    }

    /// True for what has an inside: what an arrow can join, and what
    /// other things are lined up with.
    var isSolid: Bool {
        switch self {
        case .card, .link, .shape: true
        case .arrow, .ink, .unknown: false
        }
    }
}

extension BoardDocument {
    /// The words in some blocks, a block to a line: what a copy of cards
    /// gives to an app that takes text.
    static func plainText(of blocks: [JSONValue]) -> String {
        func words(_ node: JSONValue) -> String {
            if node["type"]?.stringValue == "text" { return node["text"]?.stringValue ?? "" }
            if node["type"]?.stringValue == "hardBreak" { return "\n" }
            return (node["content"]?.arrayValue ?? []).map(words).joined()
        }
        func lines(_ node: JSONValue) -> [String] {
            let children = node["content"]?.arrayValue ?? []
            // A block whose children are text is a line. Any other block is
            // the lines of the blocks inside it.
            let isLine = children.contains { ["text", "hardBreak"].contains($0["type"]?.stringValue ?? "") }
            return isLine ? [words(node)] : children.flatMap(lines)
        }
        return blocks.flatMap(lines).filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
