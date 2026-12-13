import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// How long a large board takes: 200 cards, 50 arrows between them, and
/// 500 strokes of the pen.
///
/// A board is saved whole a third of a second after the last change, on the
/// thread that draws, as a page is, so there is a size past which working
/// on one drags. The app does not stop a board growing. The numbers are
/// printed, and the test fails when a board of this size no longer opens,
/// saves and moves in time. Run it built for release to see what the app
/// does:
/// `swift test -c release -Xswiftc -enable-testing --package-path macos --filter WhiteboardLimitTests`.
@MainActor
struct WhiteboardLimitTests {
    private static let cards = 200
    private static let arrows = 50
    private static let strokes = 500

    private func fastest(of times: Int = 5, _ work: () -> Void) -> Duration {
        let clock = ContinuousClock()
        return (0..<times).map { _ in clock.measure(work) }.min() ?? .zero
    }

    private func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
    }

    /// A card of a heading, a paragraph and three things to tick.
    private func card(_ number: Int) -> BoardItem {
        func text(_ string: String) -> String { #"[{"type":"text","text":"\#(string)"}]"# }
        let items = (1...3).map { item in
            #"{"type":"taskItem","attrs":{"blockId":"c\#(number)-t\#(item)","checked":\#(item == 1)},"content":[{"type":"paragraph","attrs":{"blockId":"c\#(number)-tp\#(item)"},"content":\#(text("Thing \(item) to do for card \(number)"))}]}"#
        }
        let blocks = [
            #"{"type":"heading","attrs":{"blockId":"c\#(number)-h","level":3},"content":\#(text("Card \(number)"))}"#,
            #"{"type":"paragraph","attrs":{"blockId":"c\#(number)-p"},"content":\#(text("The ferry sails at nine from the harbour and is back by dark."))}"#,
            #"{"type":"taskList","content":[\#(items.joined(separator: ","))]}"#,
        ].compactMap { JSONValue(text: $0) }
        let column = number % 20
        let row = number / 20
        let frame = CGRect(x: CGFloat(column) * 360, y: CGFloat(row) * 320, width: 320, height: 0)
        return BoardItem(id: "c\(number)", kind: .card(frame: frame, color: number % 5 == 0 ? .yellow : nil, blocks: blocks))
    }

    private func bigBoard() -> BoardDocument {
        var items = (0..<Self.cards).map(card)
        for number in 0..<Self.arrows {
            items.append(BoardItem(id: "a\(number)", kind: .arrow(from: .item("c\(number)"), to: .item("c\(number + 20)"), heads: .end, color: .gray)))
        }
        for number in 0..<Self.strokes {
            let x = CGFloat(number % 25) * 280
            let y = 3_400 + CGFloat(number / 25) * 60
            let points = (0..<30).map { CGPoint(x: x + CGFloat($0) * 8, y: y + CGFloat(($0 * 7) % 23)) }
            items.append(BoardItem(id: "i\(number)", kind: .ink(points: points, width: 3, color: .red)))
        }
        return BoardDocument(items: items)
    }

    @Test func aBoardOfTwoHundredCardsOpensSavesAndMovesInTime() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-board-limit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try Store(dataDir: directory.path)
        let note = try store.createNote(new: NewNote(kind: .whiteboard, title: "Big board"))
        let json = bigBoard().json

        let clock = ContinuousClock()
        var made: BoardHarness?
        let opening = clock.measure {
            let harness = BoardHarness(json)
            harness.window.layoutIfNeeded()
            made = harness
        }
        let harness = try #require(made)
        let board = harness.board
        #expect(board.document.items.count == Self.cards + Self.arrows + Self.strokes)
        #expect(harness.thingViews.count == board.document.items.count)

        // The two halves of a save: the board writes itself, the core keeps it.
        var written = ""
        let writing = fastest { written = board.json }
        var counter = 0
        let keeping = fastest {
            counter += 1
            _ = try? store.saveDocument(
                noteId: note.id, content: written.replacingOccurrences(of: "\"Card 1\"", with: "\"Card 1 \(counter)\""), origin: nil)
        }

        // What a person does on it: drag a card that an arrow is on, in steps.
        let start = harness.middle("c5")
        board.pointerDown(at: start, modifiers: [], clicks: 1)
        board.pointerDragged(to: CGPoint(x: start.x + 20, y: start.y + 20), modifiers: [])
        // The mean of forty steps, not the quickest: a step that snaps back
        // to where the last one was changes nothing and takes no time.
        let steps = 40
        let whole = clock.measure {
            for step in 1...steps {
                board.pointerDragged(to: CGPoint(x: start.x + 20 + CGFloat(step) * 7, y: start.y + 20 + CGFloat(step) * 5), modifiers: [])
            }
        }
        let dragging = whole / steps
        board.pointerUp(at: CGPoint(x: start.x + 300, y: start.y + 220), modifiers: [])
        #expect(harness.middle("c5").x > start.x + 100, "the card did move, and its view with it")
        #expect(board.view(of: "c5")?.frame.midX == harness.middle("c5").x)
        #expect(board.canUndo)

        // Type in a card.
        board.beginEditing("c7")
        let typing = fastest { harness.type("x") }
        #expect(harness.cardText("c7").contains("xxxxx"), "the letters did land")
        board.endEditingIfNeeded()
        let fitting = fastest(of: 3) { board.zoomToFit() }
        let selecting = fastest(of: 3) {
            board.perform(.selectAll)
            board.select([])
        }

        let line = { (name: String, time: Duration) in "\(name) \(String(format: "%.1f", self.milliseconds(time))) ms" }
        print("BOARD LIMIT \(Self.cards) cards, \(Self.arrows) arrows, \(Self.strokes) strokes, \(written.utf8.count / 1_000) KB: "
            + [line("open", opening), line("write", writing), line("keep", keeping), line("a step of a drag", dragging),
               line("type", typing), line("fit", fitting), line("select all", selecting)].joined(separator: ", "))

        #if DEBUG
        // Built for testing, everything is several times slower than the app.
        #expect(writing + keeping < .milliseconds(400))
        #expect(dragging < .milliseconds(150) && typing < .milliseconds(150))
        #expect(opening < .seconds(10))
        #else
        #expect(writing + keeping < .milliseconds(50), "a save of a board of this size")
        #expect(dragging < .milliseconds(16), "a card follows the pointer within a frame")
        #expect(typing < .milliseconds(16), "a key in a card is answered within a frame")
        #expect(opening < .seconds(3))
        #endif
    }
}
