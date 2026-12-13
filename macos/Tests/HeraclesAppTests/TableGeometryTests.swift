import AppKit
import Foundation
import Testing

@testable import HeraclesApp

/// How wide a table's columns are, which is arithmetic.
struct TableGeometryTests {
    private func widths(_ stored: [Double?], natural: [CGFloat], available: CGFloat) -> [CGFloat] {
        TableGeometry.columnWidths(stored: stored, natural: natural, available: available)
    }

    @Test func columnsThatSizeThemselvesShareTheRoom() {
        #expect(widths([nil, nil, nil], natural: [10, 10, 10], available: 600) == [200, 200, 200])
    }

    @Test func aLongColumnTakesMoreInProportion() {
        #expect(widths([nil, nil], natural: [100, 300], available: 800) == [200, 600])
    }

    @Test func naturalWidthsAreHeldBetween80And320() {
        #expect(widths([nil, nil], natural: [10, 1000], available: 400) == [80, 320])
    }

    @Test func aTableTooWideForTheRoomKeepsItsWidths() {
        let ten = widths(Array(repeating: nil, count: 10), natural: Array(repeating: 200, count: 10), available: 600)
        #expect(ten == Array(repeating: 200, count: 10))
    }

    @Test func storedWidthsAreKeptAndTheRestShareWhatIsLeft() {
        #expect(widths([150, nil, nil], natural: [0, 50, 50], available: 600) == [150, 225, 225])
    }

    @Test func whenEveryWidthIsStoredNothingIsShared() {
        #expect(widths([100, 100], natural: [500, 500], available: 600) == [100, 100])
    }

    @Test func aStoredWidthIsNeverUnder40() {
        #expect(widths([5, 0, -30], natural: [0, 0, 0], available: 600) == [40, 40, 40])
    }

    @Test func theWidthsAreWholePointsThatAddUpToTheRoomWhenShared() {
        let shared = widths([nil, nil, nil], natural: [10, 10, 10], available: 601)
        #expect(shared.reduce(0, +) == 601)
        #expect(shared.allSatisfy { $0 == $0.rounded() })
        let uneven = widths([nil, nil, nil], natural: [90, 170, 311], available: 700.6)
        #expect(uneven.reduce(0, +) == 700)
        #expect(uneven.allSatisfy { $0 == $0.rounded() })
    }

    @Test func aTableWithNoColumnsHasNoWidths() {
        #expect(widths([], natural: [], available: 600).isEmpty)
    }

    @Test func theNaturalWidthsDecideHowManyColumnsThereAre() {
        // A width stored for a column that is not there is not a column.
        #expect(widths([100, 100, 100], natural: [10, 10], available: 600) == [100, 100])
        #expect(widths([100], natural: [10, 10], available: 600) == [100, 500])
    }
}

/// A cell's text is measured and drawn by the engine the text view uses, so
/// that a cell does not shift when it is clicked into.
@MainActor
struct CellTextLayoutTests {
    private func cell(_ text: String, header: Bool = false, align: CellAlign? = nil) -> Block {
        var cell = Block(id: "c", kind: .tableCell, text: RichText(text))
        cell.isHeader = header
        cell.align = align
        return cell
    }

    /// The height a text view of the editor's own kind gives the same text.
    private func heightInATextView(_ text: NSAttributedString, width: CGFloat) -> CGFloat {
        let view = BlockTextView.make(editor: nil)
        view.frame = NSRect(x: 0, y: 0, width: width, height: 20)
        view.textStorage?.setAttributedString(text)
        return view.fittingHeight()
    }

    @Test func aCellIsMeasuredAsTheTextViewWouldLayItOut() {
        let layout = CellTextLayout()
        var marked = cell("Bold words and an emoji 🧭 that wrap onto a second line")
        marked.text.set(.bold, true, in: 0..<10)
        let samples = [
            cell("Tent"), cell("A sentence long enough that it has to wrap at this width, twice over"), cell("one\ntwo"),
            cell("one\n\nthree"), marked, cell("A header that wraps at this width for sure", header: true),
            cell("Right aligned text that wraps", align: .right),
        ]
        for sample in samples {
            let text = EditorTheme.attributedString(for: sample)
            for width in [120.0, 233.0] {
                #expect(layout.height(of: text, width: width) == heightInATextView(text, width: width), "\(sample.text.string) at \(width)")
            }
        }
    }

    @Test func textWrapsWhereThereIsLessRoom() {
        let layout = CellTextLayout()
        let text = EditorTheme.attributedString(for: cell("A sentence long enough that it has to wrap"))
        #expect(layout.height(of: text, width: 80) > layout.height(of: text, width: 600))
    }

    @Test func anEmptyCellIsOneLineTall() {
        let layout = CellTextLayout()
        let empty = EditorTheme.attributedString(for: cell(""))
        let oneLine = EditorTheme.attributedString(for: cell("x"))
        #expect(layout.height(of: empty, width: 120) == layout.height(of: oneLine, width: 120))
    }

    @Test func theNaturalWidthIsTheLongestLineUnwrapped() {
        let layout = CellTextLayout()
        let both = layout.naturalWidth(of: EditorTheme.attributedString(for: cell("one\ntwo three")))
        let longer = layout.naturalWidth(of: EditorTheme.attributedString(for: cell("two three")))
        #expect(abs(both - longer) <= 1)
        #expect(layout.naturalWidth(of: EditorTheme.attributedString(for: cell(""))) == 0)
    }

    @Test func aHeaderCellIsSemiboldAndACellIsAlignedAsItSays() {
        let header = EditorTheme.baseFont(for: cell("x", header: true))
        let plain = EditorTheme.baseFont(for: cell("x"))
        #expect(header.pointSize == plain.pointSize)
        #expect(header != plain)
        #expect(EditorTheme.paragraphStyle(for: cell("x", align: .right)).alignment == .right)
        #expect(EditorTheme.paragraphStyle(for: cell("x", align: .center)).alignment == .center)
        #expect(EditorTheme.paragraphStyle(for: cell("x")).alignment == EditorTheme.paragraphStyle(for: p("a", "x")).alignment)
    }

    @Test func aCellsTextIsDrawn() throws {
        // Into a picture: where there was nothing there is now ink.
        let layout = CellTextLayout()
        let text = EditorTheme.attributedString(for: cell("Tent"))
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 120, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            layout.draw(text, in: NSRect(x: 4, y: 4, width: 110, height: 30))
        }
        NSGraphicsContext.restoreGraphicsState()
        var inked = 0
        for x in 0..<120 { for y in 0..<40 where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 { inked += 1 } }
        #expect(inked > 20)
    }
}
