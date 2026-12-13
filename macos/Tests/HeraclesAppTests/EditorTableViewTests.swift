import AppKit
import Foundation
import Testing

@testable import HeraclesApp

/// A table in the editor's page: one view that draws every cell, and one
/// text view that is put over the cell being typed in.
@MainActor
struct EditorTableViewTests {
    /// A paragraph, a table of two rows of two with a header row, a paragraph.
    private func harness() -> EditorHarness {
        EditorHarness(p("a", "Above"), table("t", header: true, [["A", "B"], ["C", "D"]]), p("z", "Below"))
    }

    private func tableView(_ harness: EditorHarness, _ id: String = "t") -> TableBlockView {
        harness.editor.page.blockView(for: id) as! TableBlockView
    }

    /// Every text view there is under a view.
    private func textViews(in view: NSView) -> [BlockTextView] {
        ((view as? BlockTextView).map { [$0] } ?? []) + view.subviews.flatMap(textViews(in:))
    }

    private func frame(_ harness: EditorHarness, _ id: String) -> NSRect {
        harness.editor.page.frame(of: id) ?? .zero
    }

    @Test func aTableIsOneViewAndItsCellsHaveNone() {
        let harness = harness()
        #expect(harness.editor.page.blockView(for: "t") is TableBlockView)
        #expect(harness.editor.page.blockView(for: "tr0") == nil)
        #expect(harness.editor.page.blockView(for: "tr0c0") == nil)
        // One text view for each paragraph, and none for the table until a cell is chosen.
        #expect(textViews(in: harness.editor.page).count == 2)
        _ = harness.text("tr0c0")
        _ = harness.text("tr1c1")
        #expect(textViews(in: harness.editor.page).count == 3)
    }

    @Test func theCaretGoesIntoACellAndTypingReachesTheDocument() {
        let harness = harness()
        harness.caret("tr1c0", 1)
        #expect(harness.focused === harness.text("tr1c0"))
        #expect(harness.focused?.string == "C")
        harness.type("x")
        #expect(harness.editor.document.block("tr1c0")?.text.string == "Cx")
        #expect(harness.selection == "tr1c0|2")
        #expect(harness.host.changes == 1)
        // The text view lies inside the cell it is for.
        let view = harness.text("tr1c0")
        let onPage = view.convert(view.bounds, to: harness.editor.page)
        #expect(frame(harness, "tr1c0").contains(onPage))
        #expect(sameJSON(harness.editor.json, EditorDocument(blocks: [
            p("a", "Above"), table("t", header: true, [["A", "B"], ["Cx", "D"]]), p("z", "Below"),
        ]).json))
    }

    @Test func oneTextViewServesEveryCell() {
        let harness = harness()
        let first = harness.text("tr0c0")
        #expect(first.blockID == "tr0c0" && first.string == "A")
        let second = harness.text("tr1c1")
        #expect(first === second)
        #expect(second.blockID == "tr1c1" && second.string == "D")
        // And what was typed in one stays in it.
        harness.caret("tr0c0", 1)
        harness.type("!")
        harness.caret("tr1c1", 1)
        harness.type("?")
        #expect(harness.editor.document.block("tr0c0")?.text.string == "A!")
        #expect(harness.editor.document.block("tr1c1")?.text.string == "D?")
        #expect(harness.text("tr0c0").string == "A!")
    }

    @Test func cellsLieOnThePageInRowsAndColumns() {
        let harness = harness()
        let table = frame(harness, "t")
        for cell in ["tr0c0", "tr0c1", "tr1c0", "tr1c1"] {
            #expect(table.contains(frame(harness, cell)), "\(cell)")
            #expect(frame(harness, cell).width > 40 && frame(harness, cell).height > 20, "\(cell)")
        }
        #expect(frame(harness, "tr0c0").maxX <= frame(harness, "tr0c1").minX + 1)
        #expect(frame(harness, "tr0c0").maxY <= frame(harness, "tr1c0").minY + 1)
        #expect(frame(harness, "tr0c0").minY == frame(harness, "tr0c1").minY)
        #expect(frame(harness, "tr0c1").minX == frame(harness, "tr1c1").minX)
        #expect(harness.editor.page.frame(of: "tr0") == nil, "a row has no frame of its own")
    }

    @Test func aRowIsAsTallAsItsTallestCell() {
        let harness = EditorHarness(table("t", [["A", "B"], ["one\ntwo\nthree", "D"]]))
        let heights = tableView(harness).rowHeights
        #expect(heights.count == 2)
        #expect(heights[1] > heights[0] * 2)
        #expect(frame(harness, "tr1c0").height == frame(harness, "tr1c1").height)
    }

    @Test func aRowGrowsAsALineIsTypedIntoIt() {
        let harness = harness()
        let before = tableView(harness).rowHeights[1]
        let below = frame(harness, "z").minY
        harness.caret("tr1c0", 1)
        harness.focused?.insertText("\n", replacementRange: NSRange(location: 1, length: 0))
        harness.type("more")
        harness.editor.page.layoutBlocks()
        #expect(tableView(harness).rowHeights[1] > before)
        #expect(frame(harness, "z").minY > below)
        // The text view grew with its cell.
        let view = harness.text("tr1c0")
        #expect(view.frame.height >= view.fittingHeight())
    }

    @Test func theColumnsFillTheTextColumnWhenTheySizeThemselves() {
        let harness = harness()
        let widths = tableView(harness).columnWidths
        #expect(widths.count == 2)
        // Whole points: one of two may be a point wider.
        #expect(abs(widths[0] - widths[1]) <= 1)
        #expect(abs(widths.reduce(0, +) - (frame(harness, "t").width - EditorTheme.tableControl)) <= 1)
    }

    @Test func storedWidthsAreUsed() {
        var table = table("t", [["A", "B"], ["C", "D"]])
        table.table?.widths = [100, 200]
        let harness = EditorHarness(table)
        #expect(tableView(harness).columnWidths == [100, 200])
        #expect(abs(frame(harness, "tr0c1").width - 200) <= 1)
    }

    @Test func aBoldMarkWorksInACellAndUndoTakesItBack() {
        let harness = harness()
        harness.editor.select(.text(block: "tr0c0", range: 0..<1))
        harness.editor.toggle(.bold)
        #expect(harness.editor.document.block("tr0c0")?.text.has(.bold, in: 0..<1) == true)
        #expect(harness.selection == "tr0c0|0-1")
        harness.editor.undo()
        #expect(harness.editor.document.block("tr0c0")?.text.has(.bold, in: 0..<1) == false)
    }

    @Test func undoPutsBackACellsTextInTheModelAndInTheTextView() {
        let harness = harness()
        harness.caret("tr1c0", 1)
        harness.type("xy")
        #expect(harness.text("tr1c0").string == "Cxy")
        harness.editor.undo()
        #expect(harness.editor.document.block("tr1c0")?.text.string == "C")
        #expect(harness.text("tr1c0").string == "C")
        harness.editor.redo()
        #expect(harness.text("tr1c0").string == "Cxy")
    }

    /// Review Focus 4: the page finds a cell wherever its table is.
    @Test func aTableInsideAnotherBlockIsFoundAtAnyDepth() {
        let inside = table("t", [["A", "B"], ["C", "D"]])
        let nestings: [(String, Block)] = [
            ("a column", columns("o", [column("c1", [inside]), column("c2", [p("x", "X")])])),
            ("a toggle", toggle("o", [p("h", "Head"), inside])),
            ("a callout", callout("o", [inside])),
            ("a quote", quote("o", [inside])),
            ("a list item", bullet("o", "Item", [inside])),
        ]
        for (name, outer) in nestings {
            let harness = EditorHarness(outer)
            #expect(harness.editor.page.blockView(for: "t") is TableBlockView, "in \(name)")
            let cell = frame(harness, "tr1c1")
            #expect(cell.width > 20 && frame(harness, "t").contains(cell), "in \(name)")
            #expect(harness.editor.page.bounds.contains(frame(harness, "t")), "in \(name)")
            #expect(frame(harness, "t").width < 700, "in \(name): no wider than what holds it")
            harness.caret("tr1c1", 1)
            harness.type("!")
            #expect(harness.editor.document.block("tr1c1")?.text.string == "D!", "in \(name)")
            #expect(harness.focused?.blockID == "tr1c1", "in \(name)")
        }
    }

    @Test func aTableInAClosedToggleIsHidden() {
        let harness = EditorHarness(toggle("g", open: false, [p("h", "Head"), table("t", [["A", "B"]])]), p("z", "Below"))
        #expect(tableView(harness).isHidden)
        let closed = frame(harness, "z").minY
        harness.editor.setOpen("g", true)
        harness.editor.page.layoutBlocks()
        #expect(!tableView(harness).isHidden)
        #expect(frame(harness, "z").minY > closed)
    }

    @Test func aNoteThatCannotBeEditedShowsItsTableAndTypesNothing() {
        let harness = harness()
        harness.editor.isEditable = false
        let view = harness.text("tr0c0")
        #expect(view.string == "A")
        #expect(!view.isEditable && view.isSelectable)
        harness.caret("tr0c0", 1)
        harness.type("x")
        #expect(harness.editor.document.block("tr0c0")?.text.string == "A")
    }

    @Test func aPointOverACellNamesTheCell() {
        let harness = harness()
        let page = harness.editor.page!
        for cell in ["tr0c0", "tr0c1", "tr1c0", "tr1c1"] {
            let centre = NSPoint(x: frame(harness, cell).midX, y: frame(harness, cell).midY)
            #expect(page.stop(at: centre, nearest: true) == cell)
            let table = tableView(harness)
            let activated = table.activateCell(at: table.convert(centre, from: page))
            #expect(activated?.blockID == cell)
        }
        let above = NSPoint(x: frame(harness, "a").midX, y: frame(harness, "a").midY)
        #expect(page.stop(at: above, nearest: true) == "a")
    }

    @Test func aDragFromOutsideOverACellWouldSelectTheTable() {
        let harness = harness()
        let over = harness.editor.page.stop(at: NSPoint(x: frame(harness, "tr1c1").midX, y: frame(harness, "tr1c1").midY), nearest: true)
        #expect(harness.editor.document.blocks(from: "a", to: over ?? "") == ["a", "t"])
    }

    @Test func selectingACellAsABlockSelectsItsTable() {
        let harness = harness()
        harness.editor.select(.blocks(["tr0c1"]))
        #expect(harness.selection == "[t]")
        harness.editor.selectBlocks(["tr1c0"], extending: false)
        #expect(harness.selection == "[t]")
        harness.editor.deleteSelectedBlocks()
        #expect(harness.outline == "p#a Above\np#z Below")
    }

    @Test func aClickBesideATableSelectsIt() throws {
        let harness = harness()
        let page = harness.editor.page!
        let beside = NSPoint(x: frame(harness, "t").minX - 20, y: frame(harness, "t").midY)
        let click = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: page.convert(beside, to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: harness.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        page.mouseDown(with: click)
        #expect(harness.selection == "[t]")
    }

    @Test func theBlockHandleBesideATableIsForTheTable() {
        let harness = harness()
        harness.editor.page.showHandle(at: NSPoint(x: frame(harness, "tr1c0").midX, y: frame(harness, "tr1c0").midY))
        #expect(harness.editor.page.handleBlock == "t")
    }

    @Test func aLinkToACellRevealsIt() {
        let harness = harness()
        #expect(harness.editor.reveal("tr1c1"))
        #expect(harness.editor.reveal("t"))
        #expect(!harness.editor.reveal("nothing"))
    }

    @Test func aTableWiderThanThePageScrollsSidewaysOnly() {
        var wide = table("t", [Array(repeating: "x", count: 12)])
        wide.table?.widths = Array(repeating: 200, count: 12)
        let harness = EditorHarness(p("a", "Above"), wide)
        let table = tableView(harness)
        #expect(table.frame.width <= frame(harness, "a").width + 1)
        #expect(table.scroll.documentView?.frame.width ?? 0 >= 2_400)
        #expect(table.scroll.frame.width <= table.frame.width)
        #expect(!table.scroll.hasVerticalScroller)
        #expect(table.scroll.hasHorizontalScroller)
        // A cell out of sight to the right is brought into sight to be typed in.
        harness.caret("tr0c11", 1)
        table.reveal("tr0c11")
        #expect(table.scroll.contentView.bounds.minX > 0)
    }

    @Test func typingInACellDoesNotMeasureTheWholeTableAgain() {
        let rows = (0..<200).map { row in (0..<10).map { "Row \(row) cell \($0)" } }
        let harness = EditorHarness(table("t", rows))
        let table = tableView(harness)
        harness.caret("tr100c5", 1)
        harness.editor.page.layoutBlocks()
        let before = table.heightsMeasured
        harness.type("x")
        harness.editor.page.layoutBlocks()
        #expect(table.heightsMeasured - before <= 2)
        #expect(harness.editor.document.block("tr100c5")?.text.string == "Rxow 100 cell 5")
    }

    @Test func theTableTellsAccessibilityWhatItIs() {
        let harness = harness()
        let grid = tableView(harness).grid
        #expect(grid.accessibilityRole() == .table)
        #expect(grid.accessibilityLabel() == "Table, 2 rows, 2 columns")
    }

    @Test func aTableIsDrawn() throws {
        // Into a picture: the lines and the text of a table are ink.
        let harness = harness()
        let table = tableView(harness)
        let bitmap = try #require(table.bitmapImageRepForCachingDisplay(in: table.bounds))
        table.cacheDisplay(in: table.bounds, to: bitmap)
        // The header's tint and the lines are faint. The text is not.
        var faint = 0
        var strong = 0
        for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
                let alpha = bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0
                if alpha > 0.02 { faint += 1 }
                if alpha > 0.3 { strong += 1 }
            }
        }
        #expect(faint > 1_000)
        #expect(strong > 20)
    }
}
