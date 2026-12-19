import AppKit

/// Which of a map's kinds of topic one is, which settles its type, its
/// padding and how its look draws it.
enum TopicLevel: Sendable {
    case centre, main, other
    /// A row of the outline.
    case row
}

/// How a look draws one level of topic.
struct TopicStyle: Equatable {
    /// What the topic is filled with, of its colour.
    enum Fill {
        case none, wash, pale, solid
    }

    enum Edge {
        case none, box, underline
    }

    var font: NSFont
    var fill: Fill
    var edge: Edge
    var padding: NSSize
    var corner: CGFloat
}

/// One of the five looks a map can have: how the centre, a main topic and
/// every other topic are drawn, and its lines.
///
/// Type and padding are the same in every look, as the design's measures
/// give them, so that changing the look changes how a map is drawn and not
/// where its topics are.
struct MapLook: Equatable {
    var name: MapLookName
    /// The lines where the shape leaves the choice: a mind map and a tree
    /// to a side. An org chart's and a list's are square in every look.
    var lines: MapLine.Kind
    var lineWidth: CGFloat
    /// False for Ink, which draws in the text's colour alone.
    var usesColor: Bool

    static func named(_ name: MapLookName) -> MapLook {
        switch name {
        case .classic: MapLook(name: name, lines: .curve, lineWidth: 2, usesColor: true)
        case .boxes: MapLook(name: name, lines: .elbow, lineWidth: 1.5, usesColor: true)
        case .soft: MapLook(name: name, lines: .curve, lineWidth: 2, usesColor: true)
        case .bold: MapLook(name: name, lines: .curve, lineWidth: 3.5, usesColor: true)
        case .ink: MapLook(name: name, lines: .curve, lineWidth: 1.5, usesColor: false)
        }
    }

    /// The type of each level, the same in every look.
    static func font(for level: TopicLevel) -> NSFont {
        switch level {
        case .centre: .systemFont(ofSize: 20, weight: .semibold)
        case .main: .systemFont(ofSize: 15, weight: .medium)
        case .other: .systemFont(ofSize: 13)
        case .row: .systemFont(ofSize: 14)
        }
    }

    /// The room between a topic's edge and what is in it, the same in every
    /// look. A row of the outline has an ordinary topic's.
    static func padding(for level: TopicLevel) -> NSSize {
        switch level {
        case .centre: NSSize(width: 18, height: 12)
        case .main: NSSize(width: 12, height: 7)
        case .other, .row: NSSize(width: 6, height: 4)
        }
    }

    func style(for level: TopicLevel) -> TopicStyle {
        let (fill, edge, corner): (TopicStyle.Fill, TopicStyle.Edge, CGFloat)
        switch (name, level) {
        // The outline's rows are text alone in every look.
        case (_, .row): (fill, edge, corner) = (.none, .none, 0)
        case (.classic, .centre): (fill, edge, corner) = (.solid, .none, 14)
        case (.classic, .main): (fill, edge, corner) = (.wash, .none, 8)
        case (.classic, .other): (fill, edge, corner) = (.none, .underline, 0)
        case (.boxes, .centre): (fill, edge, corner) = (.solid, .none, 4)
        case (.boxes, _): (fill, edge, corner) = (.none, .box, 4)
        case (.soft, .centre): (fill, edge, corner) = (.solid, .none, 18)
        case (.soft, .main): (fill, edge, corner) = (.pale, .none, 14)
        case (.soft, .other): (fill, edge, corner) = (.pale, .none, 10)
        case (.bold, .centre): (fill, edge, corner) = (.solid, .none, 10)
        case (.bold, .main): (fill, edge, corner) = (.solid, .none, 8)
        case (.bold, .other): (fill, edge, corner) = (.none, .underline, 0)
        case (.ink, .centre): (fill, edge, corner) = (.none, .box, 14)
        case (.ink, .main): (fill, edge, corner) = (.none, .box, 8)
        case (.ink, .other): (fill, edge, corner) = (.none, .underline, 0)
        }
        return TopicStyle(font: Self.font(for: level), fill: fill, edge: edge, padding: Self.padding(for: level),
                          corner: corner)
    }
}
