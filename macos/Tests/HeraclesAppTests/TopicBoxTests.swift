import AppKit
import Foundation
import Testing

@testable import HeraclesApp

/// A topic with a title of plain text, a line break as a `hardBreak`.
private func titled(_ text: String, id: String = "t") -> MapTopic {
    var topic = MapTopic(id: id)
    topic.title = MindMapDocument.inline(text)
    return topic
}

@MainActor private func lineHeight(_ level: TopicLevel, _ look: MapLookName = .classic) -> CGFloat {
    EditorTheme.lineHeight(of: MapLook.named(look).style(for: level).font)
}

/// Two rects that share more than an edge.
private func overlap(_ one: CGRect, _ other: CGRect) -> Bool {
    let shared = one.intersection(other)
    return !shared.isNull && shared.width > 0 && shared.height > 0
}

@MainActor
struct TopicBoxTests {
    @Test func aBareTopicIsItsTextAndItsPadding() {
        let measurer = TopicMeasurer()
        for (level, padding) in [(TopicLevel.centre, NSSize(width: 18, height: 12)), (.main, NSSize(width: 12, height: 7)),
                                 (.other, NSSize(width: 6, height: 4))] {
            let box = measurer.box(of: titled("Trip"), level: level, look: .classic)
            #expect(box.text.origin == CGPoint(x: padding.width, y: padding.height), "\(level)")
            #expect(box.size.width == box.text.width + 2 * padding.width, "\(level)")
            #expect(box.size.height == box.text.height + 2 * padding.height, "\(level)")
            #expect(box.text.height == ceil(lineHeight(level)), "one line: \(level)")
            #expect(box.picture == nil && box.checkbox == nil && box.markers.isEmpty && box.labels.isEmpty, "\(level)")
            #expect(box.noteSign == nil && box.linkSign == nil, "\(level)")
        }
        #expect(MapLook.named(.classic).style(for: .centre).font.pointSize == 20)
        #expect(MapLook.named(.classic).style(for: .main).font.pointSize == 15)
        #expect(MapLook.named(.classic).style(for: .other).font.pointSize == 13)
        #expect(MapLook.named(.classic).style(for: .row).font.pointSize == 14)
    }

    @Test func partsAreLaidOutInOrder() {
        let measurer = TopicMeasurer()
        var topic = titled("Book the car")
        topic.image = JSONValue(text: #"{"type":"image","attrs":{"src":"heracles-image://local/a","alt":null,"title":null}}"#)
        topic.check = .todo
        topic.markers = ["🥾", "⭐️"]
        topic.note = [JSONValue(text: #"{"type":"paragraph","content":[{"type":"text","text":"Ring first"}]}"#)!]
        topic.href = "https://example.com"
        topic.labels = ["Saturday", "Coast", "Long walk", "Bring water"]
        for level in [TopicLevel.centre, .main, .other, .row] {
            let box = measurer.box(of: topic, level: level, look: .boxes)
            let picture = box.picture ?? .null
            let checkbox = box.checkbox ?? .null
            let note = box.noteSign ?? .null
            let link = box.linkSign ?? .null
            #expect(picture.size == CGSize(width: 120, height: 90), "a picture not yet loaded: \(level)")
            #expect(checkbox.size == CGSize(width: 14, height: 14), "\(level)")
            #expect(note.size == CGSize(width: 12, height: 12) && link.size == CGSize(width: 12, height: 12), "\(level)")
            #expect(box.markers.count == 2 && box.labels.count == 4, "\(level)")

            // On one line, left to right, 4 apart.
            let line = [checkbox] + box.markers + [box.text, note, link]
            for (one, next) in zip(line, line.dropFirst()) {
                #expect(abs(next.minX - one.maxX - 4) < 0.001, "\(level)")
            }
            for part in line { #expect(part.minY >= picture.maxY + 4 - 0.001, "beneath the picture: \(level)") }
            let lineBottom = line.map(\.maxY).max() ?? 0
            for label in box.labels { #expect(label.minY >= lineBottom + 4 - 0.001, "labels beneath: \(level)") }

            let all = [picture] + line + box.labels
            let inside = CGRect(origin: .zero, size: box.size)
            for (index, part) in all.enumerated() {
                #expect(inside.contains(part), "inside the topic: \(level) \(index)")
                for other in all[(index + 1)...] { #expect(!overlap(part, other), "\(level) \(index)") }
            }
        }
        // A picture once loaded is scaled to fit 240 by 180, keeping its proportions.
        measurer.setPictureSize(CGSize(width: 1200, height: 400), for: "heracles-image://local/a")
        let loaded = measurer.box(of: topic, level: .other, look: .classic)
        #expect(loaded.picture?.size == CGSize(width: 240, height: 80))
    }

    @Test func aTopicsLinesStartAtItsLeadingEdgeAndOnlyTheCentresAreCentred() throws {
        let measurer = TopicMeasurer()
        var topic = titled("a2")
        topic.labels = ["home", "a much longer label"]
        measurer.setPictureSize(CGSize(width: 200, height: 100), for: "heracles-image://local/wide")
        topic.image = .object(["type": .string("image"), "attrs": .object(["src": .string("heracles-image://local/wide")])])
        for level in [TopicLevel.main, .other, .row] {
            let box = measurer.box(of: topic, level: level, look: .classic)
            let padding = MapLook.named(.classic).style(for: level).padding.width
            #expect(box.text.minX == padding, "\(level): the title starts at the padding")
            #expect(box.labels.map(\.minX).min() == padding, "\(level): so does each row of labels")
            let picture = try #require(box.picture)
            #expect(abs(picture.midX - box.size.width / 2) < 0.5, "\(level): the picture is centred")
        }
        let centre = measurer.box(of: topic, level: .centre, look: .classic)
        #expect(abs(centre.text.midX - centre.size.width / 2) < 0.5, "the centre's title is centred")
        #expect(centre.text.minX > MapLook.named(.classic).style(for: .centre).padding.width)
    }

    @Test func aTitleWrapsAtThreeHundredAndTheCentresAtThreeSixty() {
        let measurer = TopicMeasurer()
        let long = titled(Array(repeating: "Ferry to the island at dawn", count: 8).joined(separator: " "))
        let other = measurer.box(of: long, level: .other, look: .classic)
        #expect(other.text.width <= 300 && other.text.width > 250)
        #expect(other.text.height > 2 * lineHeight(.other), "wrapped onto more lines")
        let centre = measurer.box(of: long, level: .centre, look: .classic)
        #expect(centre.text.width <= 360 && centre.text.width > 300)
        #expect(centre.text.height > 2 * lineHeight(.centre))
        // The outline gives its own width.
        let row = measurer.box(of: long, level: .row, look: .classic, widest: 500)
        #expect(row.text.width <= 500 && row.text.width > 400)
        // A short one is as wide as it is.
        let short = measurer.box(of: titled("Trip"), level: .other, look: .classic)
        #expect(short.text.width < 60)
    }

    @Test func aTopicWithNoTitleIsAsBigAsItsPlaceholder() {
        let measurer = TopicMeasurer()
        let empty = MapTopic(id: "e")
        #expect(measurer.title(of: empty, level: .other, look: .classic, isRoot: false).string == "Topic")
        #expect(measurer.title(of: empty, level: .centre, look: .classic, isRoot: true).string == "Central topic")
        let title = measurer.title(of: empty, level: .other, look: .classic, isRoot: false)
        #expect(title.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == .tertiaryLabelColor)
        #expect(measurer.box(of: empty, level: .other, look: .classic) == measurer.box(of: titled("Topic"), level: .other, look: .classic))
        #expect(measurer.box(of: empty, level: .centre, look: .classic, isRoot: true)
            == measurer.box(of: titled("Central topic"), level: .centre, look: .classic, isRoot: true))
    }

    @Test func aTopicThatStandsForANoteShowsItsName() {
        let measurer = TopicMeasurer()
        measurer.noteNamed = { id in id == "note-1" ? ("Trip plan", "🧭") : nil }
        var topic = MapTopic(id: "t")
        topic.href = "heracles://note/note-1"
        let title = measurer.title(of: topic, level: .other, look: .classic, isRoot: false)
        #expect(title.string.contains("Trip plan") && title.string.contains("🧭"))
        #expect(title.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == .labelColor)

        topic.href = "heracles://note/gone"
        let missing = measurer.title(of: topic, level: .other, look: .classic, isRoot: false)
        #expect(missing.string == "Missing note")
        #expect(missing.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == .tertiaryLabelColor)

        // A title of its own wins over the note's name.
        topic = titled("Ours")
        topic.href = "heracles://note/note-1"
        #expect(measurer.title(of: topic, level: .other, look: .classic, isRoot: false).string == "Ours")
        // And another link is no note.
        var web = MapTopic(id: "w")
        web.href = "https://example.com"
        #expect(measurer.title(of: web, level: .other, look: .classic, isRoot: false).string == "Topic")
    }

    @Test func titlesThatAreNotAShortWordHaveARealSize() {
        let measurer = TopicMeasurer()
        let titles = ["", "     ", String(repeating: "a", count: 5_000), "🧭", "رحلة إلى الجزيرة", "First line\nSecond line"]
        for text in titles {
            for level in [TopicLevel.centre, .main, .other, .row] {
                let box = measurer.box(of: titled(text), level: level, look: .soft)
                let line = lineHeight(level, .soft)
                #expect(box.size.width.isFinite && box.size.height.isFinite, "\(text.prefix(8)) \(level)")
                #expect(box.text.width.isFinite && box.text.height.isFinite, "\(text.prefix(8)) \(level)")
                #expect(box.text.width > 0 && box.text.height >= line - 0.001, "\(text.prefix(8)) \(level)")
                #expect(box.size.height >= line, "\(text.prefix(8)) \(level)")
                #expect(box.text.width <= (level == .centre ? 360 : 300), "\(text.prefix(8)) \(level)")
            }
        }
        let broken = measurer.box(of: titled("First line\nSecond line"), level: .other, look: .classic)
        #expect(broken.text.height >= 2 * lineHeight(.other) - 0.001, "a line break is a second line")
    }

    @Test func aBoxIsRememberedUntilItsTopicChanges() {
        let measurer = TopicMeasurer()
        var topic = titled("Trip")
        let first = measurer.box(of: topic, level: .main, look: .classic)
        let count = measurer.measured
        #expect(measurer.box(of: topic, level: .main, look: .classic) == first)
        #expect(measurer.measured == count, "asked again, remembered")
        // Things that do not show change nothing.
        topic.folded = true
        topic.side = .left
        _ = measurer.box(of: topic, level: .main, look: .classic)
        #expect(measurer.measured == count)
        topic.title = MindMapDocument.inline("Trip to the coast")
        _ = measurer.box(of: topic, level: .main, look: .classic)
        #expect(measurer.measured == count + 1, "a new title is measured")
        _ = measurer.box(of: topic, level: .other, look: .classic)
        #expect(measurer.measured == count + 2, "and so is another level")
        measurer.forget()
        _ = measurer.box(of: topic, level: .main, look: .classic)
        #expect(measurer.measured == count + 3, "forgotten")
    }
}
