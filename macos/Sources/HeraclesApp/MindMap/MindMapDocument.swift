import CoreGraphics
import Foundation

/// How a topic lays out its children.
enum MapStructure: String, CaseIterable, Sendable {
    case map, right, left, org, tree, timeline, fishbone
}

/// The side of the centre a main topic lies on, in a map with two.
enum MapSide: String, Sendable {
    case left, right
}

/// A topic's checkbox, ticked or not.
enum MapCheck: String, Sendable {
    case todo, done
}

enum MapLookName: String, CaseIterable, Sendable {
    case classic, boxes, soft, bold, ink
}

/// One topic of a map. Its children are not in it: the map holds each
/// parent's children in order, so that a topic is changed without copying
/// everything under it.
struct MapTopic: Equatable, Identifiable, Sendable {
    var id: String
    /// `nil` for the centre and for a floating topic.
    var parent: String?
    /// Inline nodes, as a paragraph holds.
    var title: [JSONValue] = []
    /// Blocks, as a page holds.
    var note: [JSONValue] = []
    var labels: [String] = []
    var markers: [String] = []
    var check: MapCheck?
    var href: String?
    /// The `image` node, as it was written.
    var image: JSONValue?
    var color: BoardColor?
    var structure: MapStructure?
    var side: MapSide?
    var folded = false
    /// Where a floating topic lies: its top left corner, from the middle of
    /// the centre.
    var position: CGPoint?
    /// The siblings a summary's topic sums up. `nil` for every other topic.
    var summary: [String]?
    /// Attributes this version does not use, written back as they came.
    var extraAttrs: [String: JSONValue] = [:]
    /// Children this version does not use, written back after the note.
    var extraContent: [JSONValue] = []
}

/// A frame round a run of sibling topics and everything under them.
struct MapBoundary: Equatable, Identifiable, Sendable {
    var id: String
    var topics: [String]
    var title: [JSONValue] = []
    var color: BoardColor = .gray
}

/// An arrow from one topic to another.
struct MapRelation: Equatable, Identifiable, Sendable {
    var id: String
    var from: String
    var to: String
    var title: [JSONValue] = []
}

/// A mind map, as a value.
///
/// It is stored as a page's document whose top-level nodes are the topics
/// side by side, each naming its parent, then the boundaries and the
/// relationships. The core reads the same document (`doc/mindmap.rs`) and
/// makes a map written by something else whole by the same rules.
///
/// Nothing here recurses over the map's own nesting: every walk keeps a stack
/// of its own, and a map is at most `depthLimit` deep.
///
/// The stored properties are plain `var`s because the edits live in another
/// file and a private setter stops at the file. Only this type's own files
/// change them.
struct MindMapDocument: Equatable, Sendable {
    /// How deep a topic may lie, the centre and a floating topic being 0.
    static let depthLimit = 100

    var look: MapLookName
    /// Every topic, by id.
    var topics: [String: MapTopic]
    /// Each parent's children in order, summaries' topics among them. A
    /// topic with no children has no entry.
    var childOrder: [String: [String]]
    var rootID: String
    /// Floating topics, in order.
    var floating: [String]
    var boundaries: [MapBoundary]
    var relations: [MapRelation]
    /// The `mindMap` node's attributes this version does not use.
    var extraMapAttrs: [String: JSONValue]
    /// Top-level nodes of a type this version does not know, in the order
    /// they came. They are written after the map.
    var unknownNodes: [JSONValue]

    /// A map of one centre with no title.
    init(newID: () -> String = MindMapDocument.randomID) {
        let id = newID()
        look = .classic
        topics = [id: MapTopic(id: id)]
        childOrder = [:]
        rootID = id
        floating = []
        boundaries = []
        relations = []
        extraMapAttrs = [:]
        unknownNodes = []
    }

    static func randomID() -> String {
        UUID().uuidString.lowercased()
    }

    /// No number on a map is further from its origin than this. A number past
    /// it is something else's mistake, and is pulled back.
    private static let farthest: Double = 10_000_000

    private static let topicAttrs: Set<String> = [
        "id", "parent", "side", "structure", "color", "check", "markers", "href", "folded", "x", "y", "summary",
    ]

    // MARK: Reading

    /// Read a stored document, made whole by the design's rules for a map
    /// written by something else. `nil` only when the text is not a
    /// document. `newID` names a topic, a boundary or a relationship that
    /// has no id, or one that something before it already took.
    init?(json: String, newID: () -> String = MindMapDocument.randomID) {
        guard let root = JSONValue(text: json), root["type"]?.stringValue == "doc" else { return nil }

        var look = MapLookName.classic
        var mapAttrs: [String: JSONValue]?
        var topicNodes: [JSONValue] = []
        var others: [JSONValue] = []
        var unknown: [JSONValue] = []
        for node in root["content"]?.arrayValue ?? [] {
            switch node["type"]?.stringValue {
            case "mindMap":
                // Only the first counts. A second would come back first if
                // the first were not written, so it is let go.
                guard mapAttrs == nil else { continue }
                var attrs = node["attrs"]?.objectValue ?? [:]
                if let theme = attrs.removeValue(forKey: "theme")?.stringValue.flatMap(MapLookName.init(rawValue:)) {
                    look = theme
                }
                mapAttrs = attrs
            case "mindTopic": topicNodes.append(node)
            case "mindBoundary", "mindRelation": others.append(node)
            default: unknown.append(node)
            }
        }

        // A new id is none that the document holds anywhere, so that it
        // cannot take a name something later in the document means.
        var taken = Set((topicNodes + others).compactMap { Self.string($0["attrs"]?["id"]) })
        func fresh() -> String {
            while true {
                let id = newID()
                if taken.insert(id).inserted { return id }
            }
        }
        // Topics claim their names first, because the other nodes name
        // topics. The later of two with one name is renamed.
        var used = Set<String>()
        func claim(_ node: JSONValue) -> String {
            if let id = Self.string(node["attrs"]?["id"]), used.insert(id).inserted { return id }
            let id = fresh()
            used.insert(id)
            return id
        }

        var ids = topicNodes.map(claim)
        var topics = zip(topicNodes, ids).map { Self.topic(of: $0, id: $1) }
        var index: [String: Int] = [:]
        for (at, id) in ids.enumerated() { index[id] = at }
        let parentName = topicNodes.map { Self.string($0["attrs"]?["parent"]) }
        let summaryNames = topicNodes.map { Self.names($0["attrs"]?["summary"]) }

        // The centre is the first topic with no parent that sums nothing up.
        // With none, one is made after every topic that is there.
        let centre: Int
        if let first = topicNodes.indices.first(where: { parentName[$0] == nil && summaryNames[$0].isEmpty }) {
            centre = first
        } else {
            let id = fresh()
            ids.append(id)
            topics.append(MapTopic(id: id))
            centre = topics.count - 1
        }
        let count = topics.count

        // A topic whose parent is not there, or is itself, hangs from the
        // centre. One with no parent that is not the centre floats.
        var parent: [Int?] = (0..<count).map { at in
            guard at != centre, at < topicNodes.count, let name = parentName[at] else { return nil }
            return index[name].flatMap { $0 == at ? nil : $0 } ?? centre
        }
        let floatingAt = (0..<count).filter { $0 != centre && parent[$0] == nil }
        Self.breakRings(&parent, centre: centre)
        var children = [[Int]](repeating: [], count: count)
        for at in 0..<count {
            if let above = parent[at] { children[above].append(at) }
        }
        let moved = Self.limitDepth(&parent, &children, roots: [centre] + floatingAt)

        for at in 0..<count {
            topics[at].parent = parent[at].map { ids[$0] }
            // A topic moved by the depth limit is no longer beside what it
            // summed up.
            if parent[at] != nil, !moved[at], at < topicNodes.count, !summaryNames[at].isEmpty {
                topics[at].summary = summaryNames[at]
            }
        }
        for at in floatingAt {
            let attrs = topicNodes[at]["attrs"]
            if attrs?["x"] != nil || attrs?["y"] != nil {
                topics[at].position = CGPoint(x: Self.number(attrs?["x"]), y: Self.number(attrs?["y"]))
            }
        }

        var boundaries: [MapBoundary] = []
        var relations: [MapRelation] = []
        for node in others {
            let attrs = node["attrs"]
            let id = claim(node)
            let title = Self.titleContent(of: node)
            if node["type"]?.stringValue == "mindBoundary" {
                let color = attrs?["color"]?.stringValue.flatMap(BoardColor.init(rawValue:)) ?? .gray
                boundaries.append(MapBoundary(id: id, topics: Self.names(attrs?["topics"]), title: title, color: color))
            } else {
                let from = Self.string(attrs?["from"]) ?? ""
                let to = Self.string(attrs?["to"]) ?? ""
                relations.append(MapRelation(id: id, from: from, to: to, title: title))
            }
        }

        self.look = look
        self.topics = Dictionary(uniqueKeysWithValues: topics.map { ($0.id, $0) })
        childOrder = [:]
        for at in 0..<count where !children[at].isEmpty {
            childOrder[ids[at]] = children[at].map { ids[$0] }
        }
        rootID = ids[centre]
        floating = floatingAt.map { ids[$0] }
        self.boundaries = boundaries
        self.relations = relations
        extraMapAttrs = mapAttrs ?? [:]
        unknownNodes = unknown
        makeWhole()
    }

    /// A topic's own fields, read from its node, with no parent yet.
    private static func topic(of node: JSONValue, id: String) -> MapTopic {
        let attrs = node["attrs"]?.objectValue ?? [:]
        var topic = MapTopic(id: id)
        topic.side = attrs["side"]?.stringValue.flatMap(MapSide.init(rawValue:))
        topic.structure = attrs["structure"]?.stringValue.flatMap(MapStructure.init(rawValue:))
        topic.color = attrs["color"]?.stringValue.flatMap(BoardColor.init(rawValue:))
        topic.check = attrs["check"]?.stringValue.flatMap(MapCheck.init(rawValue:))
        topic.markers = names(attrs["markers"])
        topic.href = string(attrs["href"])
        topic.folded = attrs["folded"]?.boolValue ?? false
        topic.extraAttrs = attrs.filter { !topicAttrs.contains($0.key) }

        // The first of each known child counts. A second one would take the
        // first's place if the first were empty and not written, so it is
        // let go rather than kept.
        var sawTitle = false, sawNote = false
        for child in node["content"]?.arrayValue ?? [] {
            switch child["type"]?.stringValue {
            case "mindTitle":
                if !sawTitle { topic.title = child["content"]?.arrayValue ?? [] }
                sawTitle = true
            case "mindNote":
                if !sawNote { topic.note = child["content"]?.arrayValue ?? [] }
                sawNote = true
            case "image":
                if topic.image == nil { topic.image = child }
            case "mindLabel":
                let label = plainText(child["content"]?.arrayValue ?? [])
                if !label.isEmpty, !topic.labels.contains(label) { topic.labels.append(label) }
            default:
                topic.extraContent.append(child)
            }
        }
        return topic
    }

    private static func titleContent(of node: JSONValue) -> [JSONValue] {
        let title = node["content"]?.arrayValue?.first { $0["type"]?.stringValue == "mindTitle" }
        return title?["content"]?.arrayValue ?? []
    }

    /// A string that is there and not empty.
    private static func string(_ value: JSONValue?) -> String? {
        value?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The strings of an array, and nothing of what else it holds.
    private static func names(_ value: JSONValue?) -> [String] {
        value?.arrayValue?.compactMap(\.stringValue) ?? []
    }

    /// A number as written, or 0 for what is no number, held within reach
    /// and rounded to halves as it is written, so that a map read and
    /// written comes back equal.
    private static func number(_ value: JSONValue?) -> CGFloat {
        held(value?.doubleValue ?? .nan)
    }

    /// A number as it is written and read back: 0 for one that is not
    /// finite, held within reach, and rounded to halves. An edit that puts a
    /// topic somewhere stores this, so that the map it leaves reads back
    /// equal.
    static func held(_ number: Double) -> CGFloat {
        guard number.isFinite else { return 0 }
        return CGFloat((min(max(number, -farthest), farthest) * 2).rounded() / 2)
    }

    /// A topic that is its own ancestor hangs from the centre. Of each ring
    /// of topics that name one another, the first in the document is let
    /// go, so the others keep the parents they name. As the core does it.
    private static func breakRings(_ parent: inout [Int?], centre: Int) {
        enum State { case new, onPath, done }
        var state = [State](repeating: .new, count: parent.count)
        for start in parent.indices {
            var path: [Int] = []
            var at = start
            while true {
                if state[at] == .done { break }
                if state[at] == .onPath {
                    let from = path.firstIndex(of: at) ?? 0
                    parent[path[from...].min() ?? at] = centre
                    break
                }
                state[at] = .onPath
                path.append(at)
                guard let above = parent[at] else { break }
                at = above
            }
            for index in path { state[index] = .done }
        }
    }

    /// Hang everything deeper than the limit from its ancestor at depth 99,
    /// after that ancestor's own children, in the document's order. Returns
    /// which topics were moved. As the core does it.
    private static func limitDepth(_ parent: inout [Int?], _ children: inout [[Int]], roots: [Int]) -> [Bool] {
        var moved = [Bool](repeating: false, count: parent.count)
        var stack = roots.map { ($0, 0) }
        while let (at, depth) = stack.popLast() {
            if depth + 1 < depthLimit {
                stack.append(contentsOf: children[at].map { ($0, depth + 1) })
                continue
            }
            var below: [Int] = []
            var walk = children[at]
            while let next = walk.popLast() {
                let under = children[next]
                children[next] = []
                walk.append(contentsOf: under)
                below.append(contentsOf: under)
            }
            below.sort()
            for index in below {
                parent[index] = at
                moved[index] = true
            }
            children[at].append(contentsOf: below)
        }
        return moved
    }

    // MARK: Making whole

    /// Make boundaries, summaries and relationships whole, as the design's
    /// table and "After every change" say: a relationship with an end gone
    /// is removed; a summary or a boundary keeps the names that are still
    /// its siblings, on the side of the first of them, and takes in what
    /// lies between them; a boundary with none left is removed, and a
    /// summary with none left is an ordinary topic where it lies. Each
    /// summary's topic is then put after the last topic of its run, which is
    /// where it is written.
    mutating func makeWhole() {
        relations.removeAll { $0.from == $0.to || topics[$0.from] == nil || topics[$0.to] == nil }

        // A summary that stops being one becomes an ordinary child, which may
        // move the sides of the centre's children and so the runs of the
        // others. A second round ends none, because every name a round keeps
        // is an ordinary child of the summary's parent, and so this ends
        // after at most two.
        while true {
            let made = wholeSummaries()
            for (id, names) in made { topics[id]?.summary = names }
            if !made.contains(where: { $0.1 == nil }) { break }
        }
        boundaries = wholeBoundaries()

        for (parent, order) in childOrder {
            if order.isEmpty {
                childOrder[parent] = nil
                continue
            }
            let ordinary = order.filter { topics[$0]?.summary == nil }
            guard ordinary.count < order.count else { continue }
            let isOrdinary = Set(ordinary)
            var after: [String: [String]] = [:]
            var loose: [String] = []
            for id in order where topics[id]?.summary != nil {
                if let last = topics[id]?.summary?.last, isOrdinary.contains(last) {
                    after[last, default: []].append(id)
                } else {
                    loose.append(id)
                }
            }
            childOrder[parent] = ordinary.flatMap { [$0] + (after[$0] ?? []) } + loose
        }
    }

    /// Each summary's names made whole, or `nil` for one with none left,
    /// from the map as it is. Worked out apart from `makeWhole` so that the
    /// runs it holds are let go before the map is changed.
    private func wholeSummaries() -> [(String, [String]?)] {
        var runs = Runs(self)
        return topics.values.compactMap { topic in
            guard let names = topic.summary else { return nil }
            guard let parent = topic.parent else { return (topic.id, nil) }
            return (topic.id, runs.through(names.filter { isOrdinaryChild($0, of: parent) }))
        }
    }

    /// The boundaries made whole, without those with none left.
    private func wholeBoundaries() -> [MapBoundary] {
        var runs = Runs(self)
        return boundaries.compactMap { boundary in
            let first = boundary.topics.first { topics[$0]?.parent != nil && topics[$0]?.summary == nil }
            guard let first, let parent = topics[first]?.parent else { return nil }
            guard let names = runs.through(boundary.topics.filter { isOrdinaryChild($0, of: parent) }) else { return nil }
            var boundary = boundary
            boundary.topics = names
            return boundary
        }
    }

    private func isOrdinaryChild(_ id: String, of parent: String) -> Bool {
        guard let topic = topics[id] else { return false }
        return topic.parent == parent && topic.summary == nil
    }

    /// The runs of a map, each worked out once when first asked for, so that
    /// making many summaries and boundaries whole goes through each parent's
    /// children once and not once for each of them.
    private struct Runs {
        let map: MindMapDocument
        let sides: [String: MapSide]
        /// Each run, by its parent and its side, with where each topic lies
        /// in it.
        var lines: [String: (line: [String], place: [String: Int])] = [:]

        init(_ map: MindMapDocument) {
            self.map = map
            sides = map.mainSides
        }

        /// The run from the first of some siblings to the last of them, along
        /// the run of the first, without those not on it. `nil` for none.
        mutating func through(_ siblings: [String]) -> [String]? {
            guard let first = siblings.first, let parent = map.topics[first]?.parent else { return nil }
            let side = parent == map.rootID ? sides[first] : nil
            let key = "\(side?.rawValue ?? "")/\(parent)"
            if lines[key] == nil {
                var line = map.children(of: parent)
                if let side { line = line.filter { sides[$0] == side } }
                var place: [String: Int] = [:]
                for (at, id) in line.enumerated() { place[id] = at }
                lines[key] = (line, place)
            }
            guard let entry = lines[key] else { return nil }
            let places = siblings.compactMap { entry.place[$0] }
            guard let low = places.min(), let high = places.max() else { return nil }
            return Array(entry.line[low...high])
        }
    }

    // MARK: Writing

    /// The document to store.
    var json: String {
        var content: [JSONValue] = []
        if look != .classic || !extraMapAttrs.isEmpty {
            var attrs = extraMapAttrs
            if look != .classic { attrs["theme"] = .string(look.rawValue) }
            content.append(.object(["type": .string("mindMap"), "attrs": .object(attrs)]))
        }
        for id in allTopics {
            if let topic = topics[id] { content.append(node(of: topic)) }
        }
        for boundary in boundaries {
            let attrs: [String: JSONValue] = [
                "id": .string(boundary.id), "topics": .array(boundary.topics.map(JSONValue.string)),
                "color": .string(boundary.color.rawValue),
            ]
            content.append(Self.node("mindBoundary", attrs, Self.titleNode(boundary.title)))
        }
        for relation in relations {
            let attrs: [String: JSONValue] = [
                "id": .string(relation.id), "from": .string(relation.from), "to": .string(relation.to),
            ]
            content.append(Self.node("mindRelation", attrs, Self.titleNode(relation.title)))
        }
        content.append(contentsOf: unknownNodes)
        return JSONValue.object(["type": .string("doc"), "content": .array(content)]).text
    }

    /// A topic's node. An attribute at its default is left out.
    private func node(of topic: MapTopic) -> JSONValue {
        var attrs = topic.extraAttrs
        attrs["id"] = .string(topic.id)
        if let parent = topic.parent { attrs["parent"] = .string(parent) }
        if let side = topic.side { attrs["side"] = .string(side.rawValue) }
        if let structure = topic.structure { attrs["structure"] = .string(structure.rawValue) }
        if let color = topic.color { attrs["color"] = .string(color.rawValue) }
        if let check = topic.check { attrs["check"] = .string(check.rawValue) }
        if !topic.markers.isEmpty { attrs["markers"] = .array(topic.markers.map(JSONValue.string)) }
        if let href = topic.href, !href.isEmpty { attrs["href"] = .string(href) }
        if topic.folded { attrs["folded"] = .bool(true) }
        if topic.parent == nil, topic.id != rootID, let position = topic.position {
            attrs["x"] = Self.half(position.x)
            attrs["y"] = Self.half(position.y)
        }
        if let summary = topic.summary { attrs["summary"] = .array(summary.map(JSONValue.string)) }

        var content = Self.titleNode(topic.title)
        for label in topic.labels {
            content += [Self.node("mindLabel", nil, Self.inline(label))]
        }
        if let image = topic.image { content.append(image) }
        if !topic.note.isEmpty { content.append(Self.node("mindNote", nil, topic.note)) }
        content += topic.extraContent
        return Self.node("mindTopic", attrs, content)
    }

    private static func node(_ type: String, _ attrs: [String: JSONValue]?, _ content: [JSONValue]) -> JSONValue {
        var node: [String: JSONValue] = ["type": .string(type)]
        if let attrs { node["attrs"] = .object(attrs) }
        if !content.isEmpty { node["content"] = .array(content) }
        return .object(node)
    }

    /// A `mindTitle` child, or none for no title.
    private static func titleNode(_ title: [JSONValue]) -> [JSONValue] {
        title.isEmpty ? [] : [node("mindTitle", nil, title)]
    }

    /// A number rounded to a half point, which is finer than a screen shows.
    private static func half(_ value: CGFloat) -> JSONValue {
        .number((Double(value) * 2).rounded() / 2)
    }

    // MARK: Text

    /// The words of a line of inline nodes, a line break read as a space.
    static func plainText(_ inline: [JSONValue]) -> String {
        inline.map { node in
            switch node["type"]?.stringValue {
            case "text": node["text"]?.stringValue ?? ""
            case "hardBreak": " "
            default: ""
            }
        }.joined()
    }

    /// Plain text as inline nodes, a line break as a `hardBreak`. A text
    /// node is never empty.
    static func inline(_ text: String) -> [JSONValue] {
        var inline: [JSONValue] = []
        // Split on the scalar, not the character: "\r\n" is one character.
        for (at, line) in text.components(separatedBy: "\n").enumerated() {
            if at > 0 { inline.append(.object(["type": .string("hardBreak")])) }
            var line = Substring(line)
            if line.unicodeScalars.last == "\r" { line = Substring(line.unicodeScalars.dropLast()) }
            if !line.isEmpty { inline.append(.object(["type": .string("text"), "text": .string(String(line))])) }
        }
        return inline
    }
}
