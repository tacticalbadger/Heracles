import AppKit
import Foundation
import Testing

@testable import HeraclesApp

/// Making a table, and changing one from its menus, its two buttons and
/// the edges of its columns.
@MainActor
struct EditorTableMenuTests {
    /// A paragraph, a table of three rows of three with a header row, a
    /// paragraph. The caret is in the middle cell.
    private func harness() -> EditorHarness {
        let harness = EditorHarness(
            p("a", "Above"), table("t", header: true, [["A", "B", "C"], ["D", "E", "F"], ["G", "H", "I"]]), p("z", "Below"))
        harness.caret("tr1c1", 1)
        return harness
    }

    private func tableView(_ harness: EditorHarness, _ id: String = "t") -> TableBlockView {
        harness.editor.page.blockView(for: id) as! TableBlockView
    }

    /// Each row of the table as its cells' text, a header cell in brackets.
    private func rows(_ harness: EditorHarness, _ id: String = "t") -> [String] {
        (harness.editor.document.block(id)?.children ?? []).map { row in
            row.children.map { $0.isHeader ? "[\($0.text.string)]" : $0.text.string }.joined(separator: "|")
        }
    }

    // MARK: Making one

    @Test func slashTableMakesThreeByThreeWithAHeaderAndEqualStoredWidths() {
        let harness = EditorHarness(p("a", "Above"), p("e"))
        let room = harness.editor.page.frame(of: "e")?.width ?? 0
        harness.caret("e", 0)
        harness.type("/table")
        #expect(harness.editor.slashCommands.map(\.title) == ["Table"])
        harness.press(#selector(NSResponder.insertNewline(_:)))

        #expect(harness.outline == "p#a Above\ntable#n1\n  row#n2\n    head#n3\n    head#n4\n    head#n5\n  row#n6\n    cell#n7\n    cell#n8\n    cell#n9\n  row#n10\n    cell#n11\n    cell#n12\n    cell#n13")
        #expect(harness.selection == "n3|0")
        #expect(harness.focused?.blockID == "n3")
        let widths = harness.editor.document.block("n1")?.table?.widths.compactMap { $0 } ?? []
        #expect(widths.count == 3 && Set(widths).count == 1, "three equal widths, stored, so nothing moves as it is typed in")
        #expect(abs(widths.reduce(0, +) - Double(room - EditorTheme.tableControl)) <= 3)
        // One step to undo, which gives back the line and what was typed in it.
        harness.editor.undo()
        #expect(harness.outline == "p#a Above\np#e /table")
    }

    @Test func slashTableOnALineWithTextPutsTheTableBelow() {
        let harness = EditorHarness(p("a", "Above"))
        harness.caret("a", 5)
        harness.type(" /table")
        harness.press(#selector(NSResponder.insertNewline(_:)))
        #expect(harness.outline.hasPrefix("p#a Above \ntable#n1\n  row#n2\n    head#n3"))
        #expect(harness.selection == "n3|0")
    }

    @Test func insertTableFromTheMenuBar() {
        let harness = EditorHarness(p("a", "Above"), p("e"))
        harness.caret("e", 0)
        #expect(harness.editor.canPerform(.insertTable))
        harness.editor.apply(.table(.insertTable))
        #expect(harness.editor.document.blocks.map(\.kind) == [.paragraph, .table])
        #expect(harness.editor.document.blocks[1].table?.widths.allSatisfy { $0 != nil } == true)
        #expect(harness.editor.document.cellPlace(of: harness.focused?.blockID ?? "")?.row == 0)
    }

    // MARK: Commands

    @Test func everyCommandDoesWhatItSays() {
        let cases: [(TableCommand, [String])] = [
            (.rowAbove, ["[A]|[B]|[C]", "||", "D|E|F", "G|H|I"]),
            (.rowBelow, ["[A]|[B]|[C]", "D|E|F", "||", "G|H|I"]),
            (.columnLeft, ["[A]|[]|[B]|[C]", "D||E|F", "G||H|I"]),
            (.columnRight, ["[A]|[B]|[]|[C]", "D|E||F", "G|H||I"]),
            (.moveRowUp, ["[D]|[E]|[F]", "A|B|C", "G|H|I"]),
            (.moveRowDown, ["[A]|[B]|[C]", "G|H|I", "D|E|F"]),
            (.moveColumnLeft, ["[B]|[A]|[C]", "E|D|F", "H|G|I"]),
            (.moveColumnRight, ["[A]|[C]|[B]", "D|F|E", "G|I|H"]),
            (.deleteRow, ["[A]|[B]|[C]", "G|H|I"]),
            (.deleteColumn, ["[A]|[C]", "D|F", "G|I"]),
            (.headerRow, ["A|B|C", "D|E|F", "G|H|I"]),
            (.headerColumn, ["[A]|[B]|[C]", "[D]|E|F", "[G]|H|I"]),
        ]
        for (command, expected) in cases {
            let harness = harness()
            #expect(harness.editor.canPerform(command), "\(command)")
            harness.editor.perform(command)
            #expect(rows(harness) == expected, "\(command)")
            // One step to undo.
            harness.editor.undo()
            #expect(rows(harness) == ["[A]|[B]|[C]", "D|E|F", "G|H|I"], "undoing \(command)")
        }
    }

    @Test func aColumnIsAlignedFromTheMenu() {
        let harness = harness()
        harness.editor.perform(.align(.right))
        #expect(harness.editor.document.block("t")?.children.map { $0.children[1].align } == [.right, .right, .right])
        #expect(harness.editor.isOn(.align(.right)) && !harness.editor.isOn(.align(.left)))
        // Left is what a cell is when it says nothing.
        harness.editor.perform(.align(.left))
        #expect(harness.editor.document.block("t")?.children.allSatisfy { $0.children[1].attrs["align"] == nil } == true)
        #expect(harness.editor.isOn(.align(.left)) && !harness.editor.isOn(.align(.right)))
    }

    @Test func convertToTextAndDeleteTable() {
        let converted = harness()
        converted.editor.perform(.convertToText)
        #expect(converted.outline == "p#a Above\np#tr0c0 A\np#tr0c1 B\np#tr0c2 C\np#tr1c0 D\np#tr1c1 E\np#tr1c2 F\np#tr2c0 G\np#tr2c1 H\np#tr2c2 I\np#z Below")
        #expect(converted.selection == "tr0c0|0")

        let deleted = harness()
        deleted.editor.perform(.deleteTable)
        #expect(deleted.outline == "p#a Above\np#z Below")
        #expect(deleted.selection == "a|5")
        deleted.editor.undo()
        #expect(deleted.editor.document.blocks.map(\.kind) == [.paragraph, .table, .paragraph])
    }

    @Test func theCaretStaysInItsCellOrGoesToTheOneThatTookItsPlace() {
        // Adding and moving leave the caret in the cell it was in.
        for command in [TableCommand.rowAbove, .rowBelow, .columnLeft, .columnRight, .moveRowUp, .moveColumnRight, .headerColumn, .align(.center)] {
            let harness = harness()
            harness.editor.perform(command)
            #expect(harness.selection == "tr1c1|1", "\(command)")
            #expect(harness.focused?.blockID == "tr1c1", "\(command)")
        }
        // Its row or its column gone, it is in the one that took the place.
        let row = harness()
        row.editor.perform(.deleteRow)
        #expect(row.selection == "tr2c1|0")
        let column = harness()
        column.editor.perform(.deleteColumn)
        #expect(column.selection == "tr1c2|0")
        // The last row gone, in the one before it.
        let last = harness()
        last.caret("tr2c2", 0)
        last.editor.perform(.deleteRow)
        #expect(last.selection == "tr1c2|0")
    }

    @Test func removingTheOnlyRowRemovesTheTableAndTheCaretLandsOutside() {
        let harness = EditorHarness(p("a", "Above"), table("t", [["A", "B"]]))
        harness.caret("tr0c0", 0)
        harness.editor.perform(.deleteRow)
        #expect(harness.outline == "p#a Above")
        #expect(harness.selection == "a|5")
        #expect(harness.focused?.blockID == "a")
    }

    @Test func commandsAreOnlyForACell() {
        let harness = harness()
        let inATable: [TableCommand] = [
            .rowAbove, .rowBelow, .columnLeft, .columnRight, .deleteRow, .deleteColumn, .headerRow, .headerColumn, .align(.center),
            .convertToText, .deleteTable,
        ]
        #expect(inATable.allSatisfy(harness.editor.canPerform))
        #expect(!harness.editor.canPerform(.insertTable), "a table does not go in a table")
        #expect(!harness.editor.canPerform(.resetWidths), "no width is stored")

        harness.caret("a", 0)
        #expect(!inATable.contains(where: harness.editor.canPerform))
        #expect(harness.editor.canPerform(.insertTable))
        let before = harness.outline
        for command in inATable { harness.editor.perform(command) }
        #expect(harness.outline == before)

        harness.editor.isEditable = false
        #expect(!harness.editor.canPerform(.insertTable))
    }

    @Test func movingStopsAtTheTablesEdges() {
        let harness = harness()
        harness.caret("tr0c0", 0)
        #expect(!harness.editor.canPerform(.moveRowUp) && !harness.editor.canPerform(.moveColumnLeft))
        #expect(harness.editor.canPerform(.moveRowDown) && harness.editor.canPerform(.moveColumnRight))
        harness.caret("tr2c2", 0)
        #expect(!harness.editor.canPerform(.moveRowDown) && !harness.editor.canPerform(.moveColumnRight))
        let before = harness.outline
        harness.editor.perform(.moveRowDown)
        #expect(harness.outline == before)
    }

    @Test func theHeaderItemsSayWhetherTheyAreOn() {
        let harness = harness()
        #expect(harness.editor.isOn(.headerRow) && !harness.editor.isOn(.headerColumn))
        harness.editor.perform(.headerRow)
        harness.editor.perform(.headerColumn)
        #expect(!harness.editor.isOn(.headerRow) && harness.editor.isOn(.headerColumn))
        #expect(!harness.editor.isOn(.rowAbove))
    }

    // MARK: Menus

    /// The titles of a menu's items, a separator as a dash, and those of a
    /// submenu after its own in brackets.
    private func titles(_ menu: NSMenu?) -> [String] {
        (menu?.items ?? []).map { item in
            if item.isSeparatorItem { return "-" }
            guard let submenu = item.submenu else { return item.title }
            return "\(item.title) [\(submenu.items.map(\.title).joined(separator: ", "))]"
        }
    }

    @Test func aRightClickInACellOffersTheTableMenu() throws {
        let harness = harness()
        let menu = try #require(harness.menu(rightClicking: "tr1c1", before: 0))
        let table = try #require(menu.items.first { $0.title == "Table" }?.submenu)
        #expect(titles(table) == [
            "Insert Row Above", "Insert Row Below", "Insert Column Left", "Insert Column Right", "-", "Move Row Up", "Move Row Down",
            "Move Column Left", "Move Column Right", "-", "Delete Row", "Delete Column", "-", "Header Row", "Header Column",
            "Align Column [Left, Centre, Right]", "Reset Column Widths", "-", "Convert to Text", "Delete Table",
        ])
        // Ticked when on, and greyed out when there is nothing for it to do.
        #expect(table.item(withTitle: "Header Row")?.state == .on)
        #expect(table.item(withTitle: "Header Column")?.state == .off)
        #expect(table.item(withTitle: "Reset Column Widths")?.isEnabled == false)
        #expect(table.item(withTitle: "Move Row Up")?.isEnabled == true)
        #expect(table.item(withTitle: "Align Column")?.submenu?.item(withTitle: "Left")?.state == .on)

        // Choosing one does it.
        table.performActionForItem(at: table.indexOfItem(withTitle: "Delete Row"))
        #expect(rows(harness) == ["[A]|[B]|[C]", "G|H|I"])
    }

    @Test func aRightClickOutsideATableOffersNoTableMenu() throws {
        let harness = harness()
        let menu = try #require(harness.menu(rightClicking: "a", before: 0))
        #expect(!menu.items.contains { $0.title == "Table" })
    }

    @Test func theMenuBarsListIsTheSameWithInsertTableFirst() {
        func flat(_ entries: [TableMenuEntry]) -> [String] {
            entries.flatMap { entry -> [String] in
                entry.isSeparator ? ["-"] : entry.children.isEmpty ? [entry.title] : ["\(entry.title) [\(entry.children.map(\.title).joined(separator: ", "))]"]
            }
        }
        #expect(Array(flat(BlockEditorController.tableMenu).prefix(3)) == ["Insert Table", "-", "Insert Row Above"])
        #expect(flat(BlockEditorController.tableMenu).last == "Delete Table")
        // Every command is in the menu once.
        let commands = BlockEditorController.tableMenu.flatMap { [$0.command] + $0.children.map(\.command) }.compactMap { $0 }
        #expect(commands.count == 19 && Set(commands).count == 19)
    }

    @Test func theTableContextFollowsTheCaret() {
        let harness = EditorHarness(
            p("a", "Above"), table("t", header: true, [["A", "B"], ["C", "D"]]), p("z", "Below"))
        harness.caret("a", 0)
        #expect(harness.editor.tableContext == nil)
        harness.caret("tr1c1", 0)
        #expect(harness.editor.tableContext == TableContext(headerRow: true, headerColumn: false, align: nil))
        #expect(harness.host.tableContexts.last == .some(TableContext(headerRow: true, headerColumn: false, align: nil)))
        // Moving about inside the table says nothing new.
        let said = harness.host.tableContexts.count
        harness.caret("tr0c0", 0)
        harness.caret("tr1c0", 1)
        #expect(harness.host.tableContexts.count == said)
        // A change to the table does.
        harness.editor.perform(.align(.right))
        #expect(harness.host.tableContexts.last == .some(TableContext(headerRow: true, headerColumn: false, align: .right)))
        harness.caret("z", 0)
        #expect(harness.host.tableContexts.last == .some(nil))
        harness.editor.select(.blocks(["t"]))
        #expect(harness.editor.tableContext == nil)
    }

    // MARK: The two buttons, and the edges

    @Test func theTwoButtonsAddARowAndAColumn() {
        let harness = harness()
        let table = tableView(harness)
        #expect(!table.addRow.isHidden && !table.addColumn.isHidden, "shown while the caret is in the table")
        table.addRow.performClick(nil)
        #expect(rows(harness) == ["[A]|[B]|[C]", "D|E|F", "G|H|I", "||"])
        table.addColumn.performClick(nil)
        #expect(rows(harness) == ["[A]|[B]|[C]|[]", "D|E|F|", "G|H|I|", "|||"])
        #expect(harness.selection == "tr1c1|1", "the caret stays where it was")
        // Under the table and at its right, clear of the cells.
        harness.editor.page.layoutBlocks()
        #expect(table.addRow.frame.minY >= table.scroll.frame.maxY)
        #expect(table.addColumn.frame.minX >= table.scroll.frame.maxX)

        harness.caret("a", 0)
        #expect(table.addRow.isHidden && table.addColumn.isHidden, "hidden once the caret has left")
        harness.caret("tr0c0", 0)
        harness.editor.isEditable = false
        #expect(table.addRow.isHidden && table.addColumn.isHidden, "and in a note that cannot be edited")
    }

    @Test func draggingAnEdgeStoresEveryColumnsWidth() {
        let harness = harness()
        let table = tableView(harness)
        let start = table.columnWidths
        #expect(harness.editor.document.block("t")?.table?.widths == [nil, nil, nil])
        harness.editor.beginUndoGroup()
        table.resizeColumn(0, by: 20, from: start)
        table.resizeColumn(0, by: 40, from: start)
        let stored = harness.editor.document.block("t")?.table?.widths.compactMap { $0 } ?? []
        #expect(stored == [Double(start[0] + 40), Double(start[1]), Double(start[2])])
        harness.editor.page.layoutBlocks()
        #expect(table.columnWidths == [start[0] + 40, start[1], start[2]])
        // The whole drag is one step to undo.
        harness.editor.undo()
        #expect(harness.editor.document.block("t")?.table?.widths == [nil, nil, nil])
    }

    @Test func aColumnIsNeverDraggedNarrowerThanItCanBe() {
        let harness = harness()
        let table = tableView(harness)
        table.resizeColumn(1, by: -5_000, from: table.columnWidths)
        #expect(harness.editor.document.block("t")?.table?.widths[1] == Double(TableGeometry.leastStored))
    }

    @Test func anEdgeIsFoundWithinThreePointsOfIt() {
        let harness = harness()
        let table = tableView(harness)
        let first = table.frame(ofCell: "tr1c0")!
        #expect(table.columnEdge(at: NSPoint(x: first.maxX + 2, y: first.midY)) == 0)
        #expect(table.columnEdge(at: NSPoint(x: first.maxX - 3, y: first.midY)) == 0)
        #expect(table.columnEdge(at: NSPoint(x: first.maxX - 8, y: first.midY)) == nil)
        #expect(table.columnEdge(at: NSPoint(x: first.minX, y: first.midY)) == nil, "the table's own left edge moves nothing")
        let last = table.frame(ofCell: "tr1c2")!
        #expect(table.columnEdge(at: NSPoint(x: last.maxX, y: last.midY)) == 2)
        harness.editor.isEditable = false
        #expect(table.columnEdge(at: NSPoint(x: first.maxX, y: first.midY)) == nil)
    }

    @Test func resetColumnWidthsClearsThem() {
        let harness = harness()
        let table = tableView(harness)
        table.resizeColumn(0, by: 40, from: table.columnWidths)
        #expect(harness.editor.canPerform(.resetWidths))
        harness.editor.perform(.resetWidths)
        #expect(harness.editor.document.block("t")?.table?.widths == [nil, nil, nil])
    }
}
