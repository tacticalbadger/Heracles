import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// How long a page at the limit takes: one table of 10,000 cells, which is
/// the most an import puts on a page (`PAGE_CELLS` in the core).
///
/// A note is saved whole a third of a second after typing stops, on the
/// thread that draws, so the save is what the limit is set by. The numbers
/// are printed, and the test fails when they are no longer what the limit
/// was chosen for. Run it built for release to see what the app does:
/// `swift test -c release --package-path macos --filter EditorTableLimitTests`.
@MainActor
struct EditorTableLimitTests {
    private static let rows = 1_000
    private static let columns = 10

    private func fastest(of times: Int = 5, _ work: () -> Void) -> Duration {
        let clock = ContinuousClock()
        return (0..<times).map { _ in clock.measure(work) }.min() ?? .zero
    }

    private func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
    }

    @Test func aPageAtTheLimitSavesAndAnswersInTime() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-limit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try Store(dataDir: directory.path)
        let cells = (0..<Self.rows).map { row in (0..<Self.columns).map { "Row \(row) cell \($0)" } }
        let note = try store.createNote(new: NewNote(title: "Sheet", content: doc(table("t", header: true, cells)).json))
        let stored = try #require(try store.getDocument(noteId: note.id))

        let clock = ContinuousClock()
        var harness: EditorHarness?
        let opening = clock.measure {
            let made = EditorHarness(p("placeholder"))
            made.editor.load(json: stored.content)
            made.window.layoutIfNeeded()
            made.editor.page.layoutBlocks()
            harness = made
        }
        let editor = try #require(harness).editor
        #expect(editor.document.block("t")?.children.count == Self.rows)

        // The two halves of a save: the editor writes the note, the core keeps it.
        var written = ""
        let writing = fastest { written = editor.json }
        var counter = 0
        let keeping = fastest {
            counter += 1
            _ = try? store.saveDocument(noteId: note.id, content: written.replacingOccurrences(of: "Row 0 cell 0", with: "Row 0 cell 0 \(counter)"), origin: nil)
        }

        // What a person does in it.
        let middle = "tr\(Self.rows / 2)c\(Self.columns / 2)"
        editor.select(.caret(middle, 0))
        let typing = fastest {
            harness?.type("x")
            editor.page.layoutBlocks()
        }
        let tabbing = fastest { harness?.press(#selector(NSResponder.insertTab(_:))) }
        let selecting = fastest {
            editor.select(.blocks(["t"]))
            editor.select(.caret(middle, 0))
        }
        let adding = fastest(of: 3) { editor.perform(.rowBelow) }

        let line = { (name: String, time: Duration) in "\(name) \(String(format: "%.1f", self.milliseconds(time))) ms" }
        print("TABLE LIMIT \(Self.rows * Self.columns) cells, \(written.utf8.count / 1_000) KB: "
            + [line("open", opening), line("write", writing), line("keep", keeping), line("type", typing), line("tab", tabbing),
               line("select", selecting), line("add a row", adding)].joined(separator: ", "))

        #if DEBUG
        // Built for testing, everything is several times slower than the app.
        #expect(writing + keeping < .milliseconds(400))
        #expect(typing < .milliseconds(150) && tabbing < .milliseconds(150) && selecting < .milliseconds(150))
        #else
        #expect(writing + keeping < .milliseconds(50), "a save of a page at the limit")
        #expect(typing < .milliseconds(16) && tabbing < .milliseconds(16), "a key in a cell is answered within a frame")
        #expect(selecting < .milliseconds(33) && adding < .milliseconds(100))
        #endif
        #expect(opening < .seconds(3))
    }
}
