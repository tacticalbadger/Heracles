import Foundation
import Testing

@testable import HeraclesApp

/// Run an edit on a document. Gives back the document as an outline and
/// where the edit left the selection. New blocks get the ids n1, n2, ...
private func edit(
    _ document: EditorDocument, _ change: (inout EditorDocument, inout BlockIDs) -> EditorSelection?
) -> (outline: String, selection: String) {
    var document = document
    var ids = BlockIDs.sequential()
    let selection = change(&document, &ids)
    return (outline(document), selection.map(shape) ?? "nil")
}

/// A paragraph, a table of two rows of two with a header row, a paragraph.
private var page: EditorDocument {
    doc(p("a", "Above"), table("t", header: true, [["A", "B"], ["C", "D"]]), p("z", "Below"))
}

private let tableOutline = "table#t\n  row#tr0\n    head#tr0c0 A\n    head#tr0c1 B\n  row#tr1\n    cell#tr1c0 C\n    cell#tr1c1 D"
private let pageOutline = "p#a Above\n\(tableOutline)\np#z Below"

/// What an edit that every block has must not do to a table.
struct TableKeptWholeTests {
    @Test func returnDoesNotSplitACell() {
        let result = edit(page) { $0.split("tr0c0", at: 1..<1, ids: &$1) }
        #expect(result.outline == pageOutline)
        #expect(result.selection == "none")
    }

    @Test func backspaceAtTheStartOfACellDoesNothing() {
        for cell in ["tr0c0", "tr0c1", "tr1c0"] {
            let result = edit(page) { $0.deleteBackward(atStartOf: cell, ids: &$1) }
            #expect(result.outline == pageOutline, "\(cell)")
            #expect(result.selection == "nil", "\(cell)")
        }
    }

    @Test func forwardDeleteAtTheEndOfACellDoesNothing() {
        // Not even from the last cell, with a paragraph right after the table.
        for cell in ["tr0c0", "tr0c1", "tr1c1"] {
            let result = edit(page) { document, _ in document.deleteForward(atEndOf: cell) }
            #expect(result.outline == pageOutline, "\(cell)")
            #expect(result.selection == "nil", "\(cell)")
        }
    }

    @Test func backspaceFromTheBlockAfterATableSelectsTheTable() {
        let result = edit(page) { $0.deleteBackward(atStartOf: "z", ids: &$1) }
        #expect(result.outline == pageOutline)
        #expect(result.selection == "[t]")
    }

    @Test func backspaceFromAnEmptyBlockAfterATableRemovesTheBlockAndSelectsTheTable() {
        let document = doc(p("a", "Above"), table("t", header: true, [["A", "B"], ["C", "D"]]), p("z"))
        let result = edit(document) { $0.deleteBackward(atStartOf: "z", ids: &$1) }
        #expect(result.outline == "p#a Above\n\(tableOutline)")
        #expect(result.selection == "[t]")
    }

    @Test func forwardDeleteFromTheBlockBeforeATableSelectsTheTable() {
        let result = edit(page) { document, _ in document.deleteForward(atEndOf: "a") }
        #expect(result.outline == pageOutline)
        #expect(result.selection == "[t]")
    }

    @Test func noPartOfATableIsTurnedIntoAnotherKindOfBlock() {
        let targets: [BlockTarget] = [.paragraph, .heading(1), .bullet, .todo, .quote, .callout, .toggle, .toggleHeading(2), .code, .divider, .table]
        for target in targets {
            for id in ["tr0c0", "tr1", "t"] {
                let result = edit(page) { $0.turn(id, into: target, ids: &$1) }
                #expect(result.outline == pageOutline, "\(id) into \(target)")
                #expect(result.selection == "none", "\(id) into \(target)")
            }
        }
    }

    @Test func aCellIsNotIndented() {
        var document = page
        let answer1 = document.indent("tr0c1")
        #expect(!answer1)
        let answer2 = document.outdent("tr0c1")
        #expect(!answer2)
        #expect(outline(document) == pageOutline)
    }
}

/// A table is selected, removed, moved and copied whole.
struct WholeTableTests {
    @Test func rowsAndCellsStandForTheirTable() {
        #expect(page.whole(["a", "tr0c0", "tr1", "t", "z", "a"]) == ["a", "t", "z"])
        #expect(page.whole([]) == [])
        #expect(page.tableID(holding: "tr1c1") == "t")
        #expect(page.tableID(holding: "tr0") == "t")
        #expect(page.tableID(holding: "t") == "t")
        #expect(page.tableID(holding: "a") == nil)
        #expect(page.tableID(holding: "nothing") == nil)
    }

    @Test func aCellKnowsItsPlace() {
        #expect(page.cellPlace(of: "tr1c0") == CellPlace(table: "t", row: 1, column: 0))
        #expect(page.cellPlace(of: "tr0c1") == CellPlace(table: "t", row: 0, column: 1))
        #expect(page.cellPlace(of: "t") == nil)
        #expect(page.cellPlace(of: "tr0") == nil)
        #expect(page.cellPlace(of: "a") == nil)
        // Wherever the table is.
        let nested = doc(toggle("g", [p("h", "Head"), table("t", [["A", "B"]])]))
        #expect(nested.cellPlace(of: "tr0c1") == CellPlace(table: "t", row: 0, column: 1))
    }

    @Test func aSelectionThatReachesIntoATableTakesAllOfIt() {
        #expect(page.blocks(from: "a", to: "tr0c1") == ["a", "t"])
        #expect(page.blocks(from: "tr0c0", to: "tr1c1") == ["t"])
        #expect(page.blocks(from: "tr1c0", to: "z") == ["t", "z"])
        #expect(page.blocks(from: "z", to: "tr0c0") == ["t", "z"])
        #expect(page.blocks(from: "a", to: "z") == ["a", "t", "z"])
        #expect(page.blocks(from: "tr0c1", to: "tr0c1") == ["t"])
        #expect(page.blocks(from: "a", to: "a") == ["a"])
    }

    @Test func removingACellRemovesItsTable() {
        let result = edit(page) { $0.remove(["tr0c0"], ids: &$1) }
        #expect(result.outline == "p#a Above\np#z Below")
        #expect(result.selection == "a|5")
    }

    @Test func removingATableThatIsAllThereIsLeavesAnEmptyLine() {
        let result = edit(doc(table("t", [["A", "B"]]))) { $0.remove(["t"], ids: &$1) }
        #expect(result.outline == "p#n1")
    }

    @Test func aRowOrACellIsNeverMoved() {
        var document = page
        var ids = BlockIDs.sequential()
        let answer3 = document.move(["tr0"], to: .after("z"), ids: &ids)
        #expect(!answer3)
        let answer4 = document.move(["tr0c0"], to: .before("a"), ids: &ids)
        #expect(!answer4)
        let answer5 = document.move(["a", "tr1c1"], to: .after("z"), ids: &ids)
        #expect(!answer5)
        #expect(outline(document) == pageOutline)
    }

    @Test func whatIsPutBesideACellLandsBesideItsTable() {
        var document = page
        var ids = BlockIDs.sequential()
        let answer6 = document.move(["a"], to: .after("tr0c0"), ids: &ids)
        #expect(answer6)
        #expect(outline(document) == "\(tableOutline)\np#a Above\np#z Below")
        let answer7 = document.move(["z"], to: .before("tr1"), ids: &ids)
        #expect(answer7)
        #expect(outline(document) == "p#z Below\n\(tableOutline)\np#a Above")
        let answer8 = document.insert([p("n", "New")], after: "tr1c1")
        #expect(answer8)
        #expect(outline(document) == "p#z Below\n\(tableOutline)\np#n New\np#a Above")
        let answer9 = document.insert([p("m", "More")], before: "tr0c0")
        #expect(answer9)
        #expect(outline(document) == "p#z Below\np#m More\n\(tableOutline)\np#n New\np#a Above")
    }

    @Test func aTableMovesWhole() {
        var document = page
        var ids = BlockIDs.sequential()
        let answer10 = document.move(["t"], to: .after("z"), ids: &ids)
        #expect(answer10)
        #expect(outline(document) == "p#a Above\np#z Below\n\(tableOutline)")
        // Not into itself.
        let answer11 = document.move(["t"], to: .after("tr0c0"), ids: &ids)
        #expect(!answer11)
    }

    @Test func aTableIsDuplicatedWholeAndARowOrACellIsNot() {
        var document = page
        var ids = BlockIDs.sequential()
        let answer12 = document.duplicate("tr0", ids: &ids)
        #expect(answer12 == nil)
        let answer13 = document.duplicate("tr0c0", ids: &ids)
        #expect(answer13 == nil)
        let answer14 = document.duplicate("t", ids: &ids)
        #expect(answer14 == "n1")
        let copy = "table#n1\n  row#n2\n    head#n3 A\n    head#n4 B\n  row#n5\n    cell#n6 C\n    cell#n7 D"
        #expect(outline(document) == "p#a Above\n\(tableOutline)\n\(copy)\np#z Below")
        #expect(document.block("n1")?.table == document.block("t")?.table)
    }
}

struct TablePasteTests {
    @Test func aPasteIntoACellIsItsText() {
        let result = edit(page) { $0.paste([p("x1", "x"), bullet("y1", "y", [p("y2", "under")])], at: .caret("tr0c0", 1), ids: &$1) }
        #expect(result.outline == pageOutline.replacingOccurrences(of: "head#tr0c0 A", with: "head#tr0c0 Ax⏎y⏎under"))
        #expect(result.selection == "tr0c0|10")
    }

    @Test func aPasteOverSelectedTextInACellReplacesIt() {
        let result = edit(page) { $0.paste([p("x1", "new")], at: .text(block: "tr1c0", range: 0..<1), ids: &$1) }
        #expect(result.outline == pageOutline.replacingOccurrences(of: "cell#tr1c0 C", with: "cell#tr1c0 new"))
        #expect(result.selection == "tr1c0|3")
    }

    @Test func aPastedTableGivesACellItsCellsText() {
        let pasted = table("u", [["1", "2"], ["3", "4"]])
        let result = edit(page) { $0.paste([pasted], at: .caret("tr1c1", 1), ids: &$1) }
        #expect(result.outline == pageOutline.replacingOccurrences(of: "cell#tr1c1 D", with: "cell#tr1c1 D1\t2⏎3\t4"))
    }

    @Test func marksSurviveAPasteIntoACell() {
        var bold = p("x1", "bold")
        bold.text.set(.bold, true, in: 0..<4)
        var document = page
        var ids = BlockIDs.sequential()
        _ = document.paste([bold, p("x2", "plain")], at: .caret("tr0c0", 1), ids: &ids)
        #expect(shape(document.block("tr0c0")!.text) == "[A][b:bold][\nplain]")
    }

    @Test func aPictureOrARulePastedIntoACellChangesNothing() {
        let result = edit(page) { $0.paste([image("i"), divider("d")], at: .caret("tr0c0", 1), ids: &$1) }
        #expect(result.outline == pageOutline)
    }

    @Test func aPasteOverASelectedTableTakesItsPlace() {
        for selected in [["t"], ["tr0c0"]] {
            let result = edit(page) { $0.paste([p("x1", "x")], at: .blocks(selected), ids: &$1) }
            #expect(result.outline == "p#a Above\np#n1 x\np#z Below", "\(selected)")
        }
    }

    @Test func aTablePastedInAParagraphGoesBelowIt() {
        let pasted = table("u", [["1", "2"]])
        let result = edit(doc(p("a", "Above"))) { $0.paste([pasted], at: .caret("a", 5), ids: &$1) }
        #expect(result.outline == "p#a Above\ntable#n1\n  row#n2\n    cell#n3 1\n    cell#n4 2")
        #expect(result.selection == "n4|1")
    }
}

/// After any edit a table is whole again.
struct TableMadeWholeTests {
    private func normalized(_ document: EditorDocument) -> String {
        var document = document
        var ids = BlockIDs.sequential()
        document.normalize(ids: &ids)
        return outline(document)
    }

    @Test func aShortRowIsPaddedWithNewCells() {
        let ragged = doc(table("t", [["A", "B", "C"], ["D"]]))
        #expect(normalized(ragged) == "table#t\n  row#tr0\n    cell#tr0c0 A\n    cell#tr0c1 B\n    cell#tr0c2 C\n  row#tr1\n    cell#tr1c0 D\n    cell#n1\n    cell#n2")
    }

    @Test func aTableWithNoRowsOrNoCellsGoes() {
        #expect(normalized(doc(p("a", "Above"), Block(id: "t", kind: .table))) == "p#a Above")
        let rowsOfNothing = Block(id: "t", kind: .table, children: [Block(id: "r", kind: .tableRow)])
        #expect(normalized(doc(p("a", "Above"), rowsOfNothing)) == "p#a Above")
        #expect(normalized(doc(rowsOfNothing)) == "p#n1")
    }

    @Test func aRowOutsideATableAndACellOutsideARowBecomeParagraphsOfTheirText() {
        let cells = [
            Block(id: "c1", kind: .tableCell, text: RichText("x")), Block(id: "c2", kind: .tableCell),
            Block(id: "c3", kind: .tableCell, text: RichText("y")),
        ]
        #expect(normalized(doc(Block(id: "r", kind: .tableRow, children: cells))) == "p#c1 x\np#c3 y")
        #expect(normalized(doc(p("a", "Above"), Block(id: "c", kind: .tableCell, text: RichText("lone")))) == "p#a Above\np#c lone")
    }

    @Test func whatIsInATableThatIsNotARowComesOutAfterIt() {
        var broken = table("t", [["A", "B"]])
        broken.children.insert(p("s", "Stray"), at: 0)
        broken.children[1].children.append(p("s2", "In a row"))
        #expect(normalized(doc(broken)) == "table#t\n  row#tr0\n    cell#tr0c0 A\n    cell#tr0c1 B\np#s Stray\np#s2 In a row")
    }

    @Test func aCellHoldsNothing() {
        var broken = table("t", [["A", "B"]])
        broken.children[0].children[0].children = [p("x", "inside")]
        #expect(normalized(doc(broken)) == "table#t\n  row#tr0\n    cell#tr0c0 A\n    cell#tr0c1 B\np#x inside")
    }

    @Test func theHeaderSwitchesReachTheCells() {
        var document = doc(table("t", [["A", "B"], ["C", "D"]]))
        document.update("t") { $0.table?.headerRow = true }
        #expect(normalized(document) == tableOutline)
        document.update("t") {
            $0.table?.headerRow = false
            $0.table?.headerColumn = true
        }
        #expect(normalized(document) == "table#t\n  row#tr0\n    head#tr0c0 A\n    cell#tr0c1 B\n  row#tr1\n    head#tr1c0 C\n    cell#tr1c1 D")
    }

    @Test func aTableStaysWhereItIsInsideOtherBlocks() {
        let nested = doc(callout("k", [table("t", [["A", "B"]])]), columns("row", [column("c1", [table("u", [["1", "2"]])]), column("c2", [p("x", "X")])]))
        #expect(normalized(nested) == "callout#k\n  table#t\n    row#tr0\n      cell#tr0c0 A\n      cell#tr0c1 B\ncolumns#row\n  column#c1\n    table#u\n      row#ur0\n        cell#ur0c0 1\n        cell#ur0c1 2\n  column#c2\n    p#x X")
    }
}

struct TableCaretTests {
    @Test func theCaretStopsAtCellsInReadingOrder() {
        #expect(page.stops.map(\.id) == ["a", "tr0c0", "tr0c1", "tr1c0", "tr1c1", "z"])
        #expect(page.stop(after: "tr0c1")?.id == "tr1c0")
        #expect(page.stop(before: "tr0c0")?.id == "a")
    }

    @Test func aTableInAClosedToggleIsNotAStop() {
        let folded = doc(toggle("g", open: false, [p("h", "Head"), table("t", [["A", "B"]])]), p("z", "Below"))
        #expect(folded.stops.map(\.id) == ["h", "z"])
    }

    @Test func stopsInsideAnswersAsItAlwaysDid() {
        let samples: [(EditorDocument, [String])] = [
            (page, ["t"]), (page, ["a", "z"]), (page, ["tr0"]), (page, []), (page, ["nothing"]),
            (doc(bullet("b", "B", [p("c", "C"), bullet("d", "D")]), p("e", "E")), ["b"]),
            (doc(toggle("g", open: false, [p("h", "Head"), p("i", "Hidden")]), quote("q", [p("j", "J")])), ["g", "q"]),
            (doc(columns("row", [column("c1", [p("x", "X")]), column("c2", [p("y", "Y"), image("i")])])), ["c2"]),
        ]
        for (document, ids) in samples {
            let asBefore = document.stops.map(\.id).filter { stop in ids.contains { document.isBlock(stop, inside: $0) } }
            #expect(document.stops(inside: ids) == asBefore, "\(ids)")
        }
    }

    @Test func stopsInsideIsOneWalkOfTheNote() {
        // What it replaced looked the whole note over once for every stop.
        let many = EditorDocument(blocks: (0..<20_000).map { p("p\($0)", "x") })
        let ids = many.blocks.map(\.id)
        let clock = ContinuousClock()
        var found: [String] = []
        let taken = clock.measure { found = many.stops(inside: ids) }
        #expect(found.count == 20_000)
        #expect(taken < .seconds(1))
    }
}

struct TableTextTests {
    @Test func aTableAsMarkdown() {
        #expect(page.plainText(of: ["t"]) == "| A | B |\n| --- | --- |\n| C | D |")
        #expect(page.plainText(of: ["a", "t"]) == "Above\n| A | B |\n| --- | --- |\n| C | D |")
    }

    @Test func alignmentPipesAndLineBreaksAreWrittenAsMarkdownHasThem() {
        var aligned = table("t", [["a|b", "one\ntwo", ""], ["1", "2", "3"]])
        aligned.children[0].children[0].align = .left
        aligned.children[0].children[1].align = .center
        aligned.children[0].children[2].align = .right
        #expect(doc(aligned).plainText(of: ["t"]) == "| a\\|b | one<br>two |   |\n| :--- | :---: | ---: |\n| 1 | 2 | 3 |")
    }

    @Test func aTableAsTabSeparatedText() {
        #expect(EditorDocument.tabSeparated(page.block("t")!) == "A\tB\nC\tD")
        let awkward = table("t", [["one\ntwo", "tab\there"]])
        #expect(EditorDocument.tabSeparated(awkward) == "one two\ttab here")
    }
}

struct NewTableTests {
    private let made = "table#n1\n  row#n2\n    head#n3\n    head#n4\n    head#n5\n  row#n6\n    cell#n7\n    cell#n8\n    cell#n9\n  row#n10\n    cell#n11\n    cell#n12\n    cell#n13"

    @Test func aNewTableIsThreeByThreeWithAHeaderRowAndColumnsThatSizeThemselves() {
        var ids = BlockIDs.sequential()
        let table = EditorDocument.newTable(rows: 3, columns: 3, ids: &ids)
        #expect(outline(EditorDocument(blocks: [table])) == made)
        #expect(table.table == TableSettings(headerRow: true, headerColumn: false, widths: [nil, nil, nil]))
    }

    @Test func onAnEmptyLineATableTakesItsPlace() {
        let result = edit(doc(p("a", "Above"), p("e"))) { $0.turn("e", into: .table, ids: &$1) }
        #expect(result.outline == "p#a Above\n\(made)")
        #expect(result.selection == "n3|0")
    }

    @Test func onALineWithTextATableGoesBelow() {
        let result = edit(doc(p("a", "Above"), p("z", "Below"))) { $0.turn("a", into: .table, ids: &$1) }
        #expect(result.outline == "p#a Above\n\(made)\np#z Below")
        #expect(result.selection == "n3|0")
    }

    @Test func inAListItemATableGoesAfterTheItem() {
        let result = edit(doc(bullet("b", "Item"))) { $0.turn("b", into: .table, ids: &$1) }
        #expect(result.outline == "bullet#b Item\n\(made)")
    }
}

/// What is done to a table: rows and columns added, removed and moved, its
/// headers, its alignment, its widths.
struct TableEditTests {
    /// Each row of a table as its cells' text, a header cell in brackets.
    private func rows(_ document: EditorDocument, _ id: String = "t") -> [String] {
        (document.block(id)?.children ?? []).map { row in
            row.children.map { $0.isHeader ? "[\($0.text.string)]" : $0.text.string }.joined(separator: "|")
        }
    }

    private func made(_ rows: [[String]], header: Bool = true) -> EditorDocument {
        doc(p("a", "Above"), table("t", header: header, rows), p("z", "Below"))
    }

    @Test func aTableSaysHowBigItIsAndWhichCellIsWhere() {
        let document = made([["A", "B", "C"], ["D", "E", "F"]])
        #expect(document.tableSize("t")?.rows == 2)
        #expect(document.tableSize("t")?.columns == 3)
        #expect(document.tableSize("a") == nil)
        #expect(document.cell(in: "t", row: 1, column: 2)?.id == "tr1c2")
        #expect(document.cell(in: "t", row: 2, column: 0) == nil)
        #expect(document.cell(in: "t", row: 0, column: -1) == nil)
        #expect(document.cell(in: "a", row: 0, column: 0) == nil)
    }

    @Test func aRowIsAddedAtAPlaceAndTakesItsColumnsAlignment() {
        var document = made([["A", "B"], ["C", "D"]])
        document.alignColumn(1, .right, in: "t")
        var ids = BlockIDs.sequential()
        let added = document.insertRow(in: "t", at: 1, ids: &ids)
        #expect(added)
        #expect(rows(document) == ["[A]|[B]", "|", "C|D"])
        #expect(document.cell(in: "t", row: 1, column: 0)?.id == "n2")
        #expect(document.cell(in: "t", row: 1, column: 1)?.align == .right)
        #expect(document.cell(in: "t", row: 1, column: 0)?.align == nil)

        // At the top, the new row is the header row: the switch is about the place.
        let atTop = document.insertRow(in: "t", at: 0, ids: &ids)
        #expect(atTop)
        #expect(rows(document) == ["[]|[]", "A|B", "|", "C|D"])
        #expect(document.cell(in: "t", row: 0, column: 1)?.align == .right)
    }

    @Test func aPlacePastTheEndAddsAtTheEnd() {
        var document = made([["A", "B"]])
        var ids = BlockIDs.sequential()
        let row = document.insertRow(in: "t", at: 99, ids: &ids)
        let column = document.insertColumn(in: "t", at: 99, ids: &ids)
        #expect(row && column)
        #expect(rows(document) == ["[A]|[B]|[]", "||"])
        let nowhere = document.insertRow(in: "a", at: 0, ids: &ids)
        #expect(!nowhere)
    }

    @Test func aColumnIsAddedAtAPlaceAndTakesAWidthWhenItsNeighbourHasOne() {
        var document = made([["A", "B"], ["C", "D"]])
        var ids = BlockIDs.sequential()
        let unsized = document.insertColumn(in: "t", at: 1, ids: &ids)
        #expect(unsized)
        #expect(rows(document) == ["[A]|[]|[B]", "C||D"])
        #expect(document.block("t")?.table?.widths == [nil, nil, nil])

        document.setColumnWidths([100, 150, 200], in: "t")
        let sized = document.insertColumn(in: "t", at: 1, ids: &ids)
        #expect(sized)
        #expect(document.block("t")?.table?.widths == [100, 100, 150, 200])
        let first = document.insertColumn(in: "t", at: 0, ids: &ids)
        #expect(first)
        #expect(document.block("t")?.table?.widths == [100, 100, 100, 150, 200])
        #expect(rows(document) == ["[]|[A]|[]|[]|[B]", "|C|||D"])
    }

    @Test func removingARowOrAColumn() {
        var document = made([["A", "B", "C"], ["D", "E", "F"], ["G", "H", "I"]])
        document.setColumnWidths([100, 150, 200], in: "t")
        var ids = BlockIDs.sequential()
        let row = document.removeRow(in: "t", at: 1, ids: &ids)
        let column = document.removeColumn(in: "t", at: 0, ids: &ids)
        #expect(row && column)
        #expect(rows(document) == ["[B]|[C]", "H|I"])
        #expect(document.block("t")?.table?.widths == [150, 200])
        // The first row gone, the next is the header row.
        let top = document.removeRow(in: "t", at: 0, ids: &ids)
        #expect(top)
        #expect(rows(document) == ["[H]|[I]"])
        let none = document.removeRow(in: "t", at: 5, ids: &ids)
        #expect(!none)
    }

    @Test func removingTheLastRowOrColumnRemovesTheTable() {
        var oneRow = made([["A", "B"]])
        var ids = BlockIDs.sequential()
        let row = oneRow.removeRow(in: "t", at: 0, ids: &ids)
        #expect(row)
        #expect(outline(oneRow) == "p#a Above\np#z Below")

        var oneColumn = made([["A"], ["B"]])
        let column = oneColumn.removeColumn(in: "t", at: 0, ids: &ids)
        #expect(column)
        #expect(outline(oneColumn) == "p#a Above\np#z Below")

        var alone = doc(table("t", [["A"]]))
        let last = alone.removeRow(in: "t", at: 0, ids: &ids)
        #expect(last)
        #expect(outline(alone) == "p#n1")
    }

    @Test func rowsAndColumnsMove() {
        var document = made([["A", "B", "C"], ["D", "E", "F"], ["G", "H", "I"]])
        document.setColumnWidths([100, nil, 200], in: "t")
        let down = document.moveRow(in: "t", from: 0, to: 2)
        #expect(down)
        // The header switch stays with the place, not with the row.
        #expect(rows(document) == ["[D]|[E]|[F]", "G|H|I", "A|B|C"])
        let left = document.moveColumn(in: "t", from: 2, to: 0)
        #expect(left)
        #expect(rows(document) == ["[F]|[D]|[E]", "I|G|H", "C|A|B"])
        #expect(document.block("t")?.table?.widths == [200, 100, nil])
    }

    @Test func aMoveToWhereItIsOrOffTheTableChangesNothing() {
        var document = made([["A", "B"], ["C", "D"]])
        let before = document
        let same = document.moveRow(in: "t", from: 1, to: 1)
        let off = document.moveRow(in: "t", from: 1, to: 2)
        let under = document.moveColumn(in: "t", from: 0, to: -1)
        let nowhere = document.moveColumn(in: "z", from: 0, to: 1)
        #expect(!same && !off && !under && !nowhere)
        #expect(document == before)
    }

    @Test func theHeaderSwitches() {
        var document = made([["A", "B"], ["C", "D"]])
        document.setHeaderRow(false, in: "t")
        #expect(rows(document) == ["A|B", "C|D"])
        document.setHeaderColumn(true, in: "t")
        #expect(rows(document) == ["[A]|B", "[C]|D"])
        document.setHeaderRow(true, in: "t")
        #expect(rows(document) == ["[A]|[B]", "[C]|D"])
        #expect(document.block("t")?.table == TableSettings(headerRow: true, headerColumn: true, widths: [nil, nil]))
    }

    @Test func aColumnIsAligned() {
        var document = made([["A", "B"], ["C", "D"]])
        document.alignColumn(1, .center, in: "t")
        #expect(document.block("t")?.children.map { $0.children.map(\.align) } == [[nil, .center], [nil, .center]])
        document.alignColumn(1, nil, in: "t")
        #expect(document.block("t")?.children.allSatisfy { $0.children.allSatisfy { $0.attrs["align"] == nil } } == true)
        // A column that is not there changes nothing.
        let before = document
        document.alignColumn(7, .right, in: "t")
        #expect(document == before)
    }

    @Test func widthsAreSetAndCleared() {
        var document = made([["A", "B"], ["C", "D"]])
        document.setColumnWidths([120.5, 80], in: "t")
        #expect(document.block("t")?.table?.widths == [120.5, 80])
        // As many as there are columns, whatever is given.
        document.setColumnWidths([200], in: "t")
        #expect(document.block("t")?.table?.widths == [200, nil])
        document.setColumnWidths([], in: "t")
        #expect(document.block("t")?.table?.widths == [nil, nil])
    }

    @Test func aTableBecomesText() {
        var document = made([["A", ""], ["C", "D"]])
        document.update("tr1c1") { $0.text.set(.bold, true, in: 0..<1) }
        var ids = BlockIDs.sequential()
        let selection = document.convertToText("t", ids: &ids)
        // Each cell that has any text is a paragraph, and keeps its id, so
        // a link to the cell still lands on its words.
        #expect(outline(document) == "p#a Above\np#tr0c0 A\np#tr1c0 C\np#tr1c1 D\np#z Below")
        #expect(selection.map(shape) == "tr0c0|0")
        #expect(document.block("tr1c1")?.text.has(.bold, in: 0..<1) == true)
        #expect(document.block("tr0c0")?.isHeader == false)
    }

    @Test func aTableOfEmptyCellsBecomesOneEmptyLine() {
        var document = doc(table("t", [["", ""], ["", ""]]))
        var ids = BlockIDs.sequential()
        let selection = document.convertToText("t", ids: &ids)
        #expect(outline(document) == "p#n1")
        #expect(selection.map(shape) == "n1|0")
        let nothing = document.convertToText("n1", ids: &ids)
        #expect(nothing == nil)
    }

    @Test func fromCellToCell() {
        let document = made([["A", "B"], ["C", "D"]])
        #expect(document.cell(from: "tr0c0", .next)?.id == "tr0c1")
        #expect(document.cell(from: "tr0c1", .next)?.id == "tr1c0")
        #expect(document.cell(from: "tr1c1", .next) == nil)
        #expect(document.cell(from: "tr1c0", .previous)?.id == "tr0c1")
        #expect(document.cell(from: "tr0c0", .previous) == nil)
        #expect(document.cell(from: "tr0c1", .down)?.id == "tr1c1")
        #expect(document.cell(from: "tr1c1", .down) == nil)
        #expect(document.cell(from: "tr1c0", .up)?.id == "tr0c0")
        #expect(document.cell(from: "tr0c0", .up) == nil)
        #expect(document.cell(from: "a", .next) == nil)
    }
}

/// Found by the final review: removing a block looked the whole note over
/// twice for every place the caret can stop, which with a sheet in the note
/// is thousands of times thousands.
struct BigTableTests {
    @Test func removingABlockBesideABigTableTakesNoTime() {
        let cells = (0..<600).map { row in (0..<10).map { "r\(row)c\($0)" } }
        let document = doc(p("a", "Above"), table("t", cells), p("z", "Below"))
        let clock = ContinuousClock()
        for id in ["z", "a"] {
            var copy = document
            var ids = BlockIDs.sequential()
            var selection = EditorSelection.none
            let taken = clock.measure { selection = copy.remove([id], ids: &ids) }
            #expect(taken < .milliseconds(300), "removing \(id) took \(taken)")
            #expect(copy.blocks.count == 2 && copy.block("t")?.children.count == 600)
            #expect(selection != .none)
        }
    }

    @Test func removingIsWhatItWasWhereTheCaretLands() {
        // The same answers as before, by the quicker road.
        var document = doc(p("a", "Above"), table("t", [["A", "B"]]), toggle("g", open: false, [p("h", "Head"), p("i", "Hidden")]), p("z", "Below"))
        var ids = BlockIDs.sequential()
        #expect(shape(document.remove(["g"], ids: &ids)) == "tr0c1|1")
        #expect(shape(document.remove(["t"], ids: &ids)) == "a|5")
        #expect(shape(document.remove(["a"], ids: &ids)) == "z|0")
    }
}
