import AppKit
import Foundation
import HeraclesCore
import PDFKit
import Testing

@testable import HeraclesApp

@MainActor
struct WhiteboardExportTests {
    /// A card, a shape, an arrow between them and a stroke: 600 by 300 in all.
    private func board() -> BoardHarness {
        BoardHarness([
            boardShape("shape", CGRect(x: 400, y: 0, width: 200, height: 300)),
            boardCard("card", 0, 0, text: "Book the ferry at nine"),
            boardArrow("arrow", .item("card"), .item("shape")),
            boardInk("ink", [CGPoint(x: 10, y: 200), CGPoint(x: 200, y: 260)]),
        ])
    }

    @Test func thePDFIsOnePageTheSizeOfTheBoardAndAMargin() throws {
        let harness = board()
        let bounds = try #require(harness.board.document.bounds(harness.board.layout))
        #expect(bounds.width == 600 && bounds.height == 300)
        let data = try #require(harness.board.pdfData())
        let pdf = try #require(PDFDocument(data: data))
        #expect(pdf.pageCount == 1)
        let page = try #require(pdf.page(at: 0)).bounds(for: .mediaBox)
        #expect(abs(page.width - 680) < 1 && abs(page.height - 380) < 1, "\(page)")
        // With another margin.
        let tightData = try #require(harness.board.pdfData(margin: 0))
        let tight = try #require(PDFDocument(data: tightData))
        #expect(abs((tight.page(at: 0)?.bounds(for: .mediaBox).width ?? 0) - 600) < 1)
    }

    @Test func thePDFsTextIsText() throws {
        let harness = board()
        let data = try #require(harness.board.pdfData())
        let text = try #require(PDFDocument(data: data)?.page(at: 0)?.string)
        #expect(text.contains("Book the ferry at nine"), "a card's words can be selected and searched in the PDF: \(text.debugDescription)")
    }

    @Test func thePictureIsTwiceTheSizeAndNoMoreThanTheLimit() throws {
        let harness = board()
        let png = try #require(harness.board.pngData())
        let picture = try #require(NSBitmapImageRep(data: png))
        #expect(picture.pixelsWide == 1_360 && picture.pixelsHigh == 760, "\(picture.pixelsWide) by \(picture.pixelsHigh)")
        // Something was drawn in it: it is not one flat colour.
        let corner = picture.colorAt(x: 2, y: 2)
        let inShape = picture.colorAt(x: 2 * (40 + 500), y: 2 * (40 + 150))
        #expect(corner != nil && inShape != nil && corner != inShape)

        // A board ten thousand points wide is held to eight thousand pixels.
        let wide = BoardHarness([
            boardShape("a", CGRect(x: 0, y: 0, width: 100, height: 100)), boardShape("b", CGRect(x: 9_820, y: 0, width: 100, height: 100)),
        ])
        let wideData = try #require(wide.board.pngData())
        let held = try #require(NSBitmapImageRep(data: wideData))
        #expect(held.pixelsWide == 8_000)
        #expect(abs(held.pixelsHigh - Int((8_000.0 * 180 / 10_000).rounded())) <= 1, "its height in proportion: \(held.pixelsHigh)")
    }

    @Test func whatIsSelectedIsNotDrawnAsSelected() throws {
        let harness = board()
        let plain = try #require(harness.board.pngData())
        harness.board.select(["shape", "card"])
        let selected = try #require(harness.board.pngData())
        #expect(plain == selected, "the outline and handles of a selection are the screen's, not the board's")
        #expect(harness.board.selection == ["shape", "card"], "and the selection is as it was afterwards")
        #expect(!harness.board.overlay.isHidden)
    }

    @Test func anEmptyBoardExportsNothing() {
        let harness = BoardHarness(#"{"type":"doc"}"#)
        #expect(harness.board.pdfData() == nil)
        #expect(harness.board.pngData() == nil)
        #expect(!harness.board.canPerform(.exportPDF) && !harness.board.canPerform(.exportPNG))
    }

    @Test func theZoomAndTheScrollDoNotChangeWhatIsExported() throws {
        let harness = board()
        let before = try #require(harness.board.pngData())
        harness.board.zoom(to: 2.5, around: nil)
        harness.board.center(on: CGPoint(x: 3_000, y: 3_000))
        let afterData = try #require(harness.board.pngData())
        let after = try #require(NSBitmapImageRep(data: afterData))
        let first = try #require(NSBitmapImageRep(data: before))
        #expect(after.pixelsWide == first.pixelsWide && after.pixelsHigh == first.pixelsHigh)
        let pdfData = try #require(harness.board.pdfData())
        let page = try #require(PDFDocument(data: pdfData)?.page(at: 0)).bounds(for: .mediaBox)
        #expect(abs(page.width - 680) < 1)
        #expect(harness.board.zoom == 2.5, "and exporting leaves the reader where they were")
    }

    @Test func theWindowExportsTheBoardThatIsOpen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-board-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try AppModel(store: Store(dataDir: directory.appendingPathComponent("library").path))
        let workspace = Workspace(model: model)
        let note = try #require(workspace.createNote(.whiteboard))
        let coordinator = WhiteboardCoordinator(model: model)
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = coordinator.board.scrollView
        coordinator.show(noteID: note.id, editable: true, change: nil)
        workspace.register(coordinator.board, in: workspace.tree.focusedLeafID)

        let pdf = directory.appendingPathComponent("board.pdf")
        #expect(!workspace.exportActiveWhiteboard(as: .pdf, to: pdf), "there is nothing on it yet")
        coordinator.board.change { $0.add(boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100))) }
        #expect(workspace.exportActiveWhiteboard(as: .pdf, to: pdf))
        #expect(PDFDocument(url: pdf)?.pageCount == 1)
        let png = directory.appendingPathComponent("board.png")
        #expect(workspace.exportActiveWhiteboard(as: .png, to: png))
        #expect(NSBitmapImageRep(data: try Data(contentsOf: png))?.pixelsWide == 360)

        _ = try #require(workspace.createNote(.page))
        #expect(!workspace.exportActiveWhiteboard(as: .pdf, to: directory.appendingPathComponent("page.pdf")), "a page is no board")
    }
}
