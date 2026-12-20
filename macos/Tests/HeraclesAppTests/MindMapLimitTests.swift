import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// How long a large map takes: 2,000 topics, eight deep, with titles of one
/// to six words, and twenty relationships with words.
///
/// A map is saved whole a third of a second after the last change, on the
/// thread that draws, as a page and a whiteboard are, so there is a size
/// past which working on one drags. The app does not stop a map growing.
/// The map is made in memory, the same every run. The numbers are printed
/// in one block, for `docs/status.md`. The limits are loose, a second each,
/// so that the test fails only when something has collapsed and not when
/// the machine is busy. Run it built for release to see what the app does:
/// `swift test -c release -Xswiftc -enable-testing --package-path macos --filter MindMapLimitTests`.
@MainActor
struct MindMapLimitTests {
    private static let topics = 2_000
    private static let depth = 8
    private static let relations = 20

    private func fastest(of times: Int = 5, _ work: () -> Void) -> Duration {
        let clock = ContinuousClock()
        return (0..<times).map { _ in clock.measure(work) }.min() ?? .zero
    }

    private func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
    }

    /// The map: a centre, eight main topics, a chain eight deep so that the
    /// map is that deep, and the rest hung at random from topics less deep
    /// than eight. Main topics have a colour each.
    private func bigMap() -> (json: String, deepest: Int) {
        var random = SplitMix64(state: 2026_12_18)
        let words = ["ferry", "harbour", "coast", "path", "booking", "car", "map", "budget", "tent", "boots", "train",
                     "Saturday", "lunch", "tide", "island", "camera", "tickets", "rain", "list", "friends"]
        let colours = ["blue", "green", "orange", "purple", "red", "yellow", "teal", "pink", "gray"]
        func title() -> String {
            let count = Int(random.next() % 6) + 1
            return (0..<count).map { _ in words[Int(random.next() % UInt64(words.count))] }.joined(separator: " ")
        }
        var depth: [Int] = [0]
        var parents: [Int?] = [nil]
        // Eight main topics.
        for _ in 0..<8 {
            depth.append(1)
            parents.append(0)
        }
        // A chain from the first main topic down to eight deep.
        var last = 1
        for level in 2...Self.depth {
            depth.append(level)
            parents.append(last)
            last = depth.count - 1
        }
        while depth.count < Self.topics {
            let candidates = depth.indices.filter { depth[$0] < Self.depth }
            let parent = candidates[Int(random.next() % UInt64(candidates.count))]
            depth.append(depth[parent] + 1)
            parents.append(parent)
        }
        let nodes = depth.indices.map { index -> String in
            var attrs = #""id": "t\#(index)""#
            if let parent = parents[index] { attrs += #", "parent": "t\#(parent)""# }
            if depth[index] == 1 { attrs += #", "color": "\#(colours[(index - 1) % colours.count])""# }
            return #"{"type": "mindTopic", "attrs": {\#(attrs)}, "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "\#(title())"}]}]}"#
        }
        // Twenty relationships between topics anywhere on the map, each with
        // words, each finding its way round what lies between.
        let relations = (0..<Self.relations).map { number -> String in
            let from = Int(random.next() % UInt64(Self.topics))
            let to = (from + 1 + Int(random.next() % UInt64(Self.topics - 1))) % Self.topics
            return #"{"type": "mindRelation", "attrs": {"id": "r\#(number)", "from": "t\#(from)", "to": "t\#(to)"}, "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "\#(title())"}]}]}"#
        }
        return (#"{"type": "doc", "content": ["# + (nodes + relations).joined(separator: ",") + "]}", depth.max() ?? 0)
    }

    @Test func aMapOfTwoThousandTopicsIsMeasured() throws {
        let (json, deepest) = bigMap()
        #expect(deepest == Self.depth)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-map-limit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try Store(dataDir: directory.path)
        let note = try store.createNote(new: NewNote(kind: .mindMap, title: "Big map"))

        let clock = ContinuousClock()
        let harness = MapHarness()
        let map = harness.map
        // To open: read, measure every topic for the first time, lay out.
        let opening = clock.measure { map.load(json: json) }
        #expect(map.document.topics.count == Self.topics)
        #expect(map.layout.frames.count == Self.topics, "nothing is folded")
        #expect(map.document.relations.count == Self.relations && map.layout.curves.count == Self.relations)

        // To lay out again with every box remembered.
        let laying = fastest { map.relayout() }

        // The two halves of a save: the map writes itself, the core keeps it.
        var written = ""
        let writing = fastest { written = map.json }
        var counter = 0
        let keeping = fastest {
            counter += 1
            _ = try? store.saveDocument(
                noteId: note.id, content: written.replacingOccurrences(of: #""id": "t1","#, with: #""id": "t1", "x\#(counter)": 1,"#),
                origin: nil)
        }

        // To type one letter in a deep title: measured again, laid out again,
        // and written for the save that follows.
        map.beginTyping("t\(Self.depth + 7)")
        #expect(harness.typingIn != nil)
        let typing = fastest { harness.type("x") }
        let typingAndWriting = fastest {
            harness.type("x")
            written = map.json
        }
        let typed = MindMapDocument.plainText(map.document.topics["t\(Self.depth + 7)"]?.title ?? [])
        #expect(typed.hasSuffix("xxxxxxxxxx"), "the letters did land")
        map.endTyping()

        // To draw what is in view at true size.
        map.perform(.actualSize)
        #expect(map.zoom == 1)
        let view = harness.visible
        let rep = try #require(map.canvas.bitmapImageRepForCachingDisplay(in: view))
        let drawing = fastest(of: 3) { map.canvas.cacheDisplay(in: view, to: rep) }

        let line = { (name: String, time: Duration) in
            "  \(name): \(String(format: "%.1f", self.milliseconds(time))) ms"
        }
        print(([
            "MIND MAP LIMIT \(Self.topics) topics, \(deepest) deep, \(Self.relations) relationships, \(written.utf8.count / 1_000) KB:",
            line("open (load)", opening),
            line("lay out again, boxes remembered", laying),
            line("type a letter (measure, layout)", typing),
            line("type a letter and write the map", typingAndWriting),
            line("save: write (json)", writing),
            line("save: keep (save_document)", keeping),
            line("save in all", writing + keeping),
            line("draw what is in view at zoom 1", drawing),
        ]).joined(separator: "\n"))

        // Loose: these fail only on a collapse.
        #expect(opening < .seconds(1), "open")
        #expect(laying < .seconds(1), "lay out")
        #expect(typingAndWriting < .seconds(1), "type a letter")
        #expect(writing + keeping < .seconds(1), "save")
        #expect(drawing < .seconds(1), "draw")
    }
}
