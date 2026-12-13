import AppKit
import PDFKit
import Testing

@testable import HeraclesApp

/// A PDF's pane in a window off the screen, showing a PDF drawn here.
@MainActor
final class PDFPaneHarness {
    let controller = PDFPaneController()
    let window: NSWindow
    var opened: [URL] = []
    var places: [PDFPlace] = []

    init() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = controller.view
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        window.layoutIfNeeded()
        controller.openURL = { [weak self] in self?.opened.append($0) }
        controller.onPlace = { [weak self] in self?.places.append($0) }
    }
}

@MainActor
struct PDFPaneTests {
    let files: SamplePDFFiles
    let harness: PDFPaneHarness
    var controller: PDFPaneController { harness.controller }

    init() throws {
        files = try SamplePDFFiles()
        harness = PDFPaneHarness()
    }

    @Test func itShowsThePDFsPages() throws {
        controller.show(try files.write())
        #expect(controller.pageCount == 3)
        #expect(controller.pageIndex == 0)
        #expect(!controller.isLocked)
        #expect(!controller.isMissing)
        #expect(controller.pdfView.document?.pageCount == 3)
        #expect(controller.pdfView.autoScales, "as wide as its pane to begin with")
        #expect(controller.pdfView.displayMode == .singlePageContinuous)
        #expect(controller.place == PDFPlace(pageIndex: 0, scale: nil))
    }

    @Test func theThumbnailsAreHiddenUntilAskedFor() throws {
        controller.show(try files.write())
        #expect(controller.thumbnails.isHidden)
        #expect(controller.pdfView.frame.width == controller.view.bounds.width)
        controller.thumbnailsShown = true
        #expect(!controller.thumbnails.isHidden)
        #expect(controller.thumbnails.pdfView === controller.pdfView)
        #expect(controller.pdfView.frame.minX == controller.thumbnails.frame.maxX)
        #expect(controller.pdfView.frame.maxX == controller.view.bounds.width)
        controller.thumbnailsShown = false
        #expect(controller.thumbnails.isHidden)
        #expect(controller.pdfView.frame.width == controller.view.bounds.width)
    }

    @Test func aTypedPageNumberGoesThere() throws {
        controller.show(try files.write())
        controller.goToPage("3")
        #expect(controller.pageIndex == 2)
        #expect(controller.pdfView.currentPage.flatMap { controller.pdfView.document?.index(for: $0) } == 2)
        controller.goToPage(" 2 ")
        #expect(controller.pageIndex == 1)
    }

    @Test func aPageNumberThatMakesNoSenseIsClampedOrLeft() throws {
        controller.show(try files.write())
        controller.goToPage("999")
        #expect(controller.pageIndex == 2)
        controller.goToPage("0")
        #expect(controller.pageIndex == 0)
        controller.goToPage("2")
        for nonsense in ["abc", "", "2.5", "-"] {
            controller.goToPage(nonsense)
            #expect(controller.pageIndex == 1, "\(nonsense)")
        }
        controller.goToPage("-4")
        #expect(controller.pageIndex == 0)
        // The largest and the smallest numbers there are, which no page has.
        controller.goToPage("9223372036854775807")
        #expect(controller.pageIndex == 2)
        controller.goToPage("-9223372036854775808")
        #expect(controller.pageIndex == 0)
    }

    @Test func zoomingStepsAndFitComesBack() throws {
        controller.show(try files.write())
        let fitted = controller.pdfView.scaleFactor
        controller.zoomIn()
        #expect(controller.pdfView.scaleFactor > fitted)
        #expect(!controller.pdfView.autoScales)
        #expect(controller.place.scale == controller.pdfView.scaleFactor)
        controller.zoomOut()
        controller.zoomOut()
        #expect(controller.pdfView.scaleFactor < fitted)
        controller.fitWidth()
        #expect(controller.pdfView.autoScales)
        #expect(controller.place.scale == nil)
        // It stops at the ends, however often it is asked.
        for _ in 0..<60 { controller.zoomIn() }
        #expect(controller.pdfView.scaleFactor <= 8, "\(controller.pdfView.scaleFactor) max \(controller.pdfView.maxScaleFactor) min \(controller.pdfView.minScaleFactor)")
        for _ in 0..<120 { controller.zoomOut() }
        #expect(controller.pdfView.scaleFactor >= 0.1)
    }

    @Test func findGoesToTheNextAndRoundAgain() throws {
        controller.show(try files.write())
        controller.findText = "morning"
        var visited: [Int] = []
        for _ in 0..<4 {
            controller.find()
            visited.append(controller.pageIndex)
        }
        #expect(visited == [0, 1, 2, 0], "one on each page, then round to the first")
        #expect(controller.pdfView.currentSelection?.string?.lowercased() == "morning")
        #expect(!controller.notFound)
        controller.find(backwards: true)
        #expect(controller.pageIndex == 2, "and back round the other way")
        controller.find(backwards: true)
        #expect(controller.pageIndex == 1)
    }

    @Test func aWordThatIsNowhereTurnsTheFieldRed() throws {
        controller.show(try files.write())
        controller.goToPage("2")
        controller.findText = "zebra"
        controller.find()
        #expect(controller.notFound)
        #expect(controller.pageIndex == 1, "and the reader stays where they were")
        controller.findText = "zebr"
        #expect(!controller.notFound, "typing again clears it")
    }

    @Test func findWithNothingTypedDoesNothing() throws {
        controller.show(try files.write())
        controller.goToPage("2")
        for nothing in ["", "   "] {
            controller.findText = nothing
            controller.find()
            #expect(!controller.notFound)
            #expect(controller.pageIndex == 1)
        }
    }

    @Test func aLockedPDFIsShownLockedAndTheBarWaits() throws {
        controller.show(try files.write(password: "harbour"))
        #expect(controller.isLocked)
        #expect(!controller.isMissing)
        #expect(controller.pageCount == 0)
        controller.goToPage("2")
        controller.zoomIn()
        controller.findText = "morning"
        controller.find()
        #expect(controller.pageIndex == 0)
        #expect(!controller.notFound)

        // The view asks for the password itself. When it is given:
        #expect(controller.pdfView.document?.unlock(withPassword: "harbour") == true)
        #expect(!controller.isLocked)
        #expect(controller.pageCount == 3)
        controller.goToPage("2")
        #expect(controller.pageIndex == 1)
    }

    @Test func aFileThatIsGoneIsSaid() throws {
        controller.show(nil)
        #expect(controller.isMissing)
        #expect(controller.pageCount == 0)
        controller.show(files.folder.appendingPathComponent("not there.pdf"))
        #expect(controller.isMissing)
        // Nothing the bar does crashes with nothing to show.
        controller.goToPage("1")
        controller.zoomIn()
        controller.fitWidth()
        controller.findText = "x"
        controller.find()
        #expect(!controller.notFound)
        // And a file that is there puts it right.
        controller.show(try files.write())
        #expect(!controller.isMissing)
        #expect(controller.pageCount == 3)
    }

    @Test func onlyWebAndMailLinksAreOpened() throws {
        controller.show(try files.write())
        let links = [
            "https://example.com/ferries", "http://example.com", "mailto:harbour@example.com", "file:///etc/passwd",
            "heracles://note/abc", "javascript:alert(1)", "smb://server/share", "x-apple.systempreferences:",
        ]
        for link in links {
            controller.pdfViewWillClick(onLink: controller.pdfView, with: try #require(URL(string: link)))
        }
        #expect(harness.opened.map(\.absoluteString) == ["https://example.com/ferries", "http://example.com", "mailto:harbour@example.com"])
    }

    @Test func thePlaceIsKeptAndPutBack() throws {
        let file = try files.write()
        controller.show(file)
        controller.goToPage("3")
        controller.zoomIn()
        let place = controller.place
        #expect(place.pageIndex == 2)
        #expect(place.scale != nil)
        #expect(harness.places.last == place, "whoever keeps the place was told")

        let other = PDFPaneHarness()
        other.controller.show(file)
        other.controller.restore(place)
        #expect(other.controller.pageIndex == 2)
        #expect(other.controller.pdfView.scaleFactor == place.scale)
        #expect(!other.controller.pdfView.autoScales)
        // A place past the end of another PDF is its last page.
        other.controller.show(try files.write("Short.pdf", pages: [["Only"]]))
        other.controller.restore(PDFPlace(pageIndex: 7, scale: nil))
        #expect(other.controller.pageIndex == 0)
        #expect(other.controller.pdfView.autoScales)
    }
}
