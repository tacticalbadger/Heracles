import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// How long the largest page a PDF can make takes in the editor: the most
/// of a PDF's pages that go in one made page, with the most text
/// (`MADE_PAGE_PAGES` and `MADE_PAGE_TEXT` in the core's `formats/pdf.rs`).
///
/// A note is saved whole a third of a second after typing stops, on the
/// thread that draws, so the save is what the limits are set by, as it is
/// for tables. The numbers are printed, and the test fails when they are no
/// longer what the limits were chosen for. Run it built for release to see
/// what the app does:
/// `swift test -c release -Xswiftc -enable-testing --package-path macos --filter PDFTextLimitTests`.
@MainActor
struct PDFTextLimitTests {
    /// The limits as the core has them. The test that a made page is cut
    /// at them is the core's own.
    private static let pages = 200
    private static let text = 1024 * 1024

    private func fastest(of times: Int = 5, _ work: () -> Void) -> Duration {
        let clock = ContinuousClock()
        return (0..<times).map { _ in clock.measure(work) }.min() ?? .zero
    }

    private func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
    }

    /// A page of a PDF as PDFKit reads one: lines of about eighty letters.
    private func page(_ number: Int, bytes: Int) -> String {
        let line = "Page \(number): the ferry sails at nine from the harbour and is back by dark, weather allowing."
        return Array(repeating: line, count: max(1, bytes / (line.utf8.count + 1))).joined(separator: "\n")
    }

    /// Measure the page made from a PDF whose pages have this text.
    private func measure(_ name: String, pages: [String]) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-pdf-limit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try Store(dataDir: directory.appendingPathComponent("library").path)
        // The core reads no PDF: a PDF's first bytes, and the text an app read.
        let file = directory.appendingPathComponent("Manual.pdf")
        try Data("%PDF-1.4\n".utf8).write(to: file)
        let pdf = try store.importPdf(path: file.path, parentId: nil, text: PdfText(pages: pages, copyable: true))
        let made = try store.pageFromPdf(noteId: pdf.id)
        #expect(try store.listNotes().filter { $0.parentId == made.id }.isEmpty, "at the limit it is still one page")
        let stored = try #require(try store.getDocument(noteId: made.id))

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
        let blocks = editor.document.blocks
        #expect(blocks.count == pages.count * 2 - 1, "a paragraph for each page and a divider between")

        // The two halves of a save: the editor writes the note, the core keeps it.
        var written = ""
        let writing = fastest { written = editor.json }
        var counter = 0
        let keeping = fastest {
            counter += 1
            _ = try? store.saveDocument(
                noteId: made.id, content: written.replacingOccurrences(of: "Page 1:", with: "Page 1 \(counter):"), origin: nil)
        }

        // What a person does in it.
        let middle = try #require(blocks[blocks.count / 2 - (blocks.count / 2) % 2].kind == .paragraph ? blocks[blocks.count / 2 - (blocks.count / 2) % 2] : nil)
        editor.select(.caret(middle.id, 0))
        let typing = fastest {
            harness?.type("x")
            editor.page.layoutBlocks()
        }
        let selecting = fastest {
            editor.select(.blocks([middle.id]))
            editor.select(.caret(middle.id, 0))
        }

        let line = { (name: String, time: Duration) in "\(name) \(String(format: "%.1f", self.milliseconds(time))) ms" }
        print("PDF TEXT LIMIT \(name): \(pages.count) pages, \(written.utf8.count / 1_000) KB: "
            + [line("open", opening), line("write", writing), line("keep", keeping), line("type", typing), line("select", selecting)]
            .joined(separator: ", "))

        #if DEBUG
        // Built for testing, everything is several times slower than the app.
        #expect(writing + keeping < .milliseconds(400))
        #expect(typing < .milliseconds(150) && selecting < .milliseconds(150))
        #else
        #expect(writing + keeping < .milliseconds(50), "a save of a page at the limit")
        #expect(typing < .milliseconds(16), "a key is answered within a frame")
        #expect(selecting < .milliseconds(33))
        #endif
        #expect(opening < .seconds(3))
    }

    @Test func aPageMadeOfTheMostTextSavesAndAnswersInTime() throws {
        // Just under the limit, so that it is one page: 200 pages of 5 KB.
        let each = (Self.text - 4_096) / Self.pages
        try measure("full pages", pages: (1...Self.pages).map { page($0, bytes: each) })
    }

    @Test func aPageMadeOfTheMostPagesSavesAndAnswersInTime() throws {
        // Slides: a line to a page.
        try measure("one line a page", pages: (1...Self.pages).map { page($0, bytes: 1) })
    }
}
