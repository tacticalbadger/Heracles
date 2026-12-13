import AppKit
import Foundation
import Testing

@testable import HeraclesApp

private let tab = #selector(NSResponder.insertTab(_:))
private let backtab = #selector(NSResponder.insertBacktab(_:))
private let returnKey = #selector(NSResponder.insertNewline(_:))
private let backspace = #selector(NSResponder.deleteBackward(_:))
private let up = #selector(NSResponder.moveUp(_:))
private let down = #selector(NSResponder.moveDown(_:))
private let left = #selector(NSResponder.moveLeft(_:))
private let right = #selector(NSResponder.moveRight(_:))
private let escape = #selector(NSResponder.cancelOperation(_:))

/// A row has no stored id. Loaded, the two rows are n1 and n2, and what
/// is made next starts at n3.
private let tableOutline = "table#t\n  row#n1\n    head#tr0c0 A\n    head#tr0c1 B\n  row#n2\n    cell#tr1c0 C\n    cell#tr1c1 D"
private let pageOutline = "p#a Above\n\(tableOutline)\np#z Below"

/// The keys that are different in a cell of a table.
@MainActor
struct EditorTableKeyTests {
    /// A paragraph, a table of two rows of two with a header row, a paragraph.
    private func harness() -> EditorHarness {
        EditorHarness(p("a", "Above"), table("t", header: true, [["A", "B"], ["C", "D"]]), p("z", "Below"))
    }

    private func board() -> NSPasteboard { NSPasteboard(name: NSPasteboard.Name("heracles-test-\(UUID().uuidString)")) }

    @Test func tabGoesToTheNextCellWithItsTextSelected() {
        let harness = harness()
        harness.caret("tr0c0", 0)
        harness.press(tab)
        #expect(harness.selection == "tr0c1|0-1")
        #expect(harness.focused?.blockID == "tr0c1")
        harness.press(tab)
        #expect(harness.selection == "tr1c0|0-1")
        // What is typed takes the place of what was selected, as in a spreadsheet.
        harness.type("x")
        #expect(harness.editor.document.block("tr1c0")?.text.string == "x")
        #expect(harness.outline.contains("row#n2\n    cell#tr1c0 x"))
    }

    @Test func shiftTabGoesBackAndStopsAtTheFirstCell() {
        let harness = harness()
        harness.caret("tr0c1", 0)
        harness.press(backtab)
        #expect(harness.selection == "tr0c0|0-1")
        harness.press(backtab)
        #expect(harness.selection == "tr0c0|0-1")
        #expect(harness.outline == pageOutline)
    }

    @Test func tabInTheLastCellAddsARow() {
        let harness = harness()
        harness.caret("tr1c1", 1)
        harness.press(tab)
        #expect(harness.outline == "p#a Above\n\(tableOutline)\n  row#n3\n    cell#n4\n    cell#n5\np#z Below")
        #expect(harness.selection == "n4|0")
        #expect(harness.focused?.blockID == "n4")
        // One step to undo, and the caret goes back to where it was.
        harness.editor.undo()
        #expect(harness.outline == pageOutline)
        #expect(harness.selection == "tr1c1|1")
    }

    @Test func returnIsANewLineInTheCell() {
        let harness = harness()
        harness.caret("tr1c0", 1)
        harness.press(returnKey)
        harness.type("x")
        #expect(harness.editor.document.block("tr1c0")?.text.string == "C\nx")
        #expect(harness.editor.document.tableSize("t")?.rows == 2)
        #expect(harness.selection == "tr1c0|3")
    }

    @Test func upAndDownKeepTheColumn() {
        let harness = harness()
        harness.caret("tr0c1", 0)
        harness.press(down)
        #expect(harness.selection.hasPrefix("tr1c1|"))
        harness.press(down)
        #expect(harness.selection.hasPrefix("z|"))
        harness.caret("tr1c0", 0)
        harness.press(up)
        #expect(harness.selection.hasPrefix("tr0c0|"))
        harness.press(up)
        #expect(harness.selection.hasPrefix("a|"))
    }

    @Test func upAndDownInsideACellOfSeveralLinesAreTheTextViewsOwn() {
        let harness = EditorHarness(table("t", [["one\ntwo", "B"], ["C", "D"]]))
        harness.caret("tr0c0", 1)
        harness.press(down)
        #expect(harness.selection.hasPrefix("tr0c0|"), "still in the cell, on its second line")
        harness.press(down)
        #expect(harness.selection.hasPrefix("tr1c0|"))
    }

    @Test func intoATableFromOutsideLandsInTheColumnUnderTheCaret() {
        // One line, long enough to end over the table's second column.
        let line = "A line of words that is long enough to end past the middle of it"
        let harness = EditorHarness(p("a", line), table("t", [["A", "B"], ["C", "D"]]), p("z", line))
        #expect(harness.text("a").lines.count == 1)
        harness.caret("a", 0)
        harness.press(down)
        #expect(harness.selection.hasPrefix("tr0c0|"))
        harness.caret("a", (line as NSString).length)
        harness.press(down)
        #expect(harness.selection.hasPrefix("tr0c1|"))
        harness.caret("z", 0)
        harness.press(up)
        #expect(harness.selection.hasPrefix("tr1c0|"))
        harness.caret("z", (line as NSString).length)
        harness.press(up)
        #expect(harness.selection.hasPrefix("tr1c1|"))
    }

    @Test func leftAndRightAtTheEdgesGoByReadingOrder() {
        let harness = harness()
        harness.caret("tr0c1", 1)
        harness.press(right)
        #expect(harness.selection == "tr1c0|0")
        harness.caret("tr1c1", 1)
        harness.press(right)
        #expect(harness.selection == "z|0")
        harness.caret("tr0c0", 0)
        harness.press(left)
        #expect(harness.selection == "a|5")
    }

    @Test func backspaceAtTheStartOfACellDoesNothing() {
        let harness = harness()
        harness.caret("tr1c0", 0)
        harness.press(backspace)
        #expect(harness.outline == pageOutline)
        #expect(harness.selection == "tr1c0|0")
        #expect(!harness.editor.canUndo)
        #expect(harness.host.changes == 0)
        // Inside the text it deletes, as anywhere.
        harness.caret("tr1c0", 1)
        harness.press(backspace)
        #expect(harness.editor.document.block("tr1c0")?.text.string == "")
    }

    @Test func backspaceAfterATableSelectsItAndAgainRemovesIt() {
        let harness = harness()
        harness.caret("z", 0)
        harness.press(backspace)
        #expect(harness.selection == "[t]")
        #expect(harness.outline == pageOutline)
        _ = harness.editor.handleBlockKey(harness.key(51))
        #expect(harness.outline == "p#a Above\np#z Below")
    }

    @Test func escapeSelectsTheTable() {
        let harness = harness()
        harness.caret("tr1c0", 1)
        harness.press(escape)
        #expect(harness.selection == "[t]")
    }

    @Test func shiftAndAnArrowOutOfACellSelectsTheTable() {
        let harness = harness()
        harness.caret("tr1c1", 1)
        harness.press(#selector(NSResponder.moveDownAndModifySelection(_:)))
        #expect(harness.selection == "[t z]")
        harness.caret("tr0c0", 0)
        harness.press(#selector(NSResponder.moveUpAndModifySelection(_:)))
        #expect(harness.selection == "[a t]")
        harness.caret("tr0c0", 0)
        harness.press(#selector(NSResponder.moveDownAndModifySelection(_:)))
        #expect(harness.selection == "[t]")
    }

    @Test func aSlashInACellIsASlash() {
        let harness = harness()
        harness.caret("tr1c0", 1)
        harness.type(" /")
        #expect(harness.editor.slashCommands.isEmpty)
        #expect(harness.editor.document.block("tr1c0")?.text.string == "C /")
    }

    @Test func markdownAtTheStartOfACellStaysAsTypedAndMarksAroundWordsWork() {
        let harness = EditorHarness(table("t", [["", ""], ["", ""]]))
        harness.caret("tr0c0", 0)
        harness.type("# ")
        harness.caret("tr0c1", 0)
        harness.type("- ")
        harness.caret("tr1c0", 0)
        harness.type("1. ")
        #expect(harness.outline == "table#t\n  row#n1\n    cell#tr0c0 # \n    cell#tr0c1 - \n  row#n2\n    cell#tr1c0 1. \n    cell#tr1c1")
        harness.caret("tr1c1", 0)
        harness.type("**b**")
        #expect(harness.editor.document.block("tr1c1")?.text.string == "b")
        #expect(harness.editor.document.block("tr1c1")?.text.has(.bold, in: 0..<1) == true)
    }

    @Test func theFormatMenusBlocksDoNothingInACell() {
        let harness = harness()
        harness.caret("tr0c0", 1)
        for target in [BlockTarget.heading(1), .bullet, .quote, .code, .divider, .paragraph] {
            harness.editor.apply(.block(target))
            #expect(harness.outline == pageOutline, "\(target)")
            #expect(harness.selection == "tr0c0|1", "\(target)")
        }
        #expect(!harness.editor.canUndo)
    }

    @Test func aPasteIntoACellIsText() {
        let harness = harness()
        let board = board()
        board.clearContents()
        board.setString(doc(p("x", "one"), bullet("y", "two")).json, forType: BlockEditorController.pasteboardType)
        harness.caret("tr0c0", 1)
        #expect(harness.editor.paste(from: board))
        #expect(harness.editor.document.block("tr0c0")?.text.string == "Aone\ntwo")
        #expect(harness.outline == pageOutline.replacingOccurrences(of: "head#tr0c0 A", with: "head#tr0c0 Aone⏎two"))
        #expect(harness.selection == "tr0c0|8")
        #expect(harness.text("tr0c0").string == "Aone\ntwo")
    }

    @Test func plainTextOfSeveralLinesPastedIntoACellStaysInTheCell() {
        let harness = harness()
        let board = board()
        board.clearContents()
        board.setString("one\ntwo", forType: .string)
        harness.caret("tr1c1", 1)
        #expect(harness.editor.paste(from: board))
        #expect(harness.editor.document.block("tr1c1")?.text.string == "Done\ntwo")
        #expect(harness.editor.document.tableSize("t")?.rows == 2)
    }

    @Test func aTablePastedFromASpreadsheetArrivesAsATable() {
        let harness = EditorHarness(p("a", "Above"), p("e"))
        harness.host.converted = doc(table("u", header: true, [["Item", "Qty"], ["Tent", "1"]])).json
        let board = board()
        board.clearContents()
        board.setString("<table><tr><th>Item</th><th>Qty</th></tr><tr><td>Tent</td><td>1</td></tr></table>", forType: .html)
        harness.caret("e", 0)
        #expect(harness.editor.paste(from: board))
        #expect(harness.outline == "p#a Above\ntable#n1\n  row#n2\n    head#n3 Item\n    head#n4 Qty\n  row#n5\n    cell#n6 Tent\n    cell#n7 1")
        #expect(harness.editor.page.blockView(for: "n1") is TableBlockView)
    }

    @Test func aTableCopiedAloneIsTabSeparatedTextAndWithOtherBlocksIsMarkdown() {
        let harness = harness()
        let board = board()
        harness.editor.select(.blocks(["t"]))
        #expect(harness.editor.copySelection(to: board))
        #expect(board.string(forType: .string) == "A\tB\nC\tD")
        #expect(board.string(forType: BlockEditorController.pasteboardType)?.contains("tableHeader") == true)

        harness.editor.select(.blocks(["a", "t"]))
        #expect(harness.editor.copySelection(to: board))
        #expect(board.string(forType: .string) == "Above\n| A | B |\n| --- | --- |\n| C | D |")
    }

    /// Review Focus 2: an undo takes away the cell the caret is in.
    @Test func undoWhileTheCaretIsInACellThatGoes() {
        let harness = harness()
        harness.caret("tr1c1", 1)
        harness.press(tab)
        harness.type("x")
        #expect(harness.editor.document.block("n4")?.text.string == "x")
        harness.editor.undo()
        #expect(harness.editor.document.block("n4")?.text.string == "")
        harness.editor.undo()
        #expect(harness.outline == pageOutline)
        // The keyboard is somewhere real, and what is typed lands there.
        #expect(harness.selection == "tr1c1|1")
        #expect(harness.focused?.blockID == "tr1c1")
        harness.type("y")
        #expect(harness.outline == pageOutline.replacingOccurrences(of: "cell#tr1c1 D", with: "cell#tr1c1 Dy"))
    }

    @Test func redoBringsTheRowAndTheCaretBack() {
        let harness = harness()
        harness.caret("tr1c1", 1)
        harness.press(tab)
        harness.editor.undo()
        harness.editor.redo()
        #expect(harness.editor.document.tableSize("t")?.rows == 3)
        #expect(harness.selection == "n4|0")
        harness.type("z")
        #expect(harness.editor.document.block("n4")?.text.string == "z")
    }

    @Test func aTableThatGoesWhileItIsTypedInDoesNotKeepTheKeyboard() {
        // The same note, saved elsewhere without its table.
        let harness = harness()
        harness.caret("tr1c1", 1)
        let cellEditor = harness.focused
        #expect(cellEditor?.blockID == "tr1c1")
        harness.editor.load(json: doc(p("a", "Above"), p("z", "Below")).json)
        #expect(harness.outline == "p#a Above\np#z Below")
        #expect(harness.window.firstResponder !== cellEditor, "a text view over a cell that is gone is not typed in")
        // And if a key reaches it all the same, it changes nothing.
        cellEditor?.insertText("x", replacementRange: NSRange(location: 0, length: 0))
        #expect(harness.outline == "p#a Above\np#z Below")
        #expect(harness.host.changes == 0)
    }

    @Test func aPlainLineIsAsTallAsALineThatIsLaidOut() {
        // Plain text on one line is given its font's line height without
        // being laid out. A letter with an accent is laid out.
        let harness = EditorHarness(table("t", header: true, [["Tent", "Tént"], ["Lamp", "Làmp"], ["x", "one\ntwo"]]))
        let table = harness.editor.page.blockView(for: "t") as! TableBlockView
        let single = EditorHarness(table: [["Tent"], ["Tént"]])
        let heights = (single.editor.page.blockView(for: "t") as! TableBlockView).rowHeights
        #expect(heights[0] == heights[1])
        #expect(table.rowHeights[0] == table.rowHeights[1])
        let headers = EditorHarness(table: [["Tent"]], header: true)
        let accented = EditorHarness(table: [["Tént"]], header: true)
        #expect((headers.editor.page.blockView(for: "t") as! TableBlockView).rowHeights
            == (accented.editor.page.blockView(for: "t") as! TableBlockView).rowHeights)
    }
}

extension EditorHarness {
    /// An editor on a note that is one table.
    convenience init(table rows: [[String]], header: Bool = false) {
        self.init(HeraclesAppTests.table("t", header: header, rows))
    }
}
