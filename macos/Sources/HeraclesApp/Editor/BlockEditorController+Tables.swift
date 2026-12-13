import AppKit

/// Something done to the table the caret is in, or for `insertTable`, a
/// table made where the caret is.
public enum TableCommand: Hashable, Sendable {
    case insertTable
    case rowAbove, rowBelow, columnLeft, columnRight
    case moveRowUp, moveRowDown, moveColumnLeft, moveColumnRight
    case deleteRow, deleteColumn
    case headerRow, headerColumn
    case align(CellAlign)
    case resetWidths, convertToText, deleteTable
}

/// One line of the table menu: a command, a submenu, or a separator.
struct TableMenuEntry {
    var title = ""
    var command: TableCommand?
    var children: [TableMenuEntry] = []

    var isSeparator: Bool { command == nil && children.isEmpty }
    static let separator = TableMenuEntry()
}

/// What the menu bar needs to know of the table the caret is in, to tick
/// its items. There is none when the caret is not in a table.
public struct TableContext: Equatable, Sendable {
    public var headerRow: Bool
    public var headerColumn: Bool
    /// How the caret's cell is aligned, when it says.
    public var align: CellAlign?

    public init(headerRow: Bool, headerColumn: Bool, align: CellAlign?) {
        self.headerRow = headerRow
        self.headerColumn = headerColumn
        self.align = align
    }
}

public extension BlockEditorHost {
    /// The caret went into a table or out of one, or the table it is in
    /// was changed. A host that has no menus to keep in step need not care.
    func editor(_ editor: BlockEditorController, tableContextChanged context: TableContext?) {}
}

extension BlockEditorController {
    // MARK: The menu

    /// The table menu, once: in the menu bar under Format, and, without
    /// its first two lines, in the menu a right-click brings up in a cell.
    static let tableMenu: [TableMenuEntry] = [
        TableMenuEntry(title: "Insert Table", command: .insertTable),
        .separator,
        TableMenuEntry(title: "Insert Row Above", command: .rowAbove),
        TableMenuEntry(title: "Insert Row Below", command: .rowBelow),
        TableMenuEntry(title: "Insert Column Left", command: .columnLeft),
        TableMenuEntry(title: "Insert Column Right", command: .columnRight),
        .separator,
        TableMenuEntry(title: "Move Row Up", command: .moveRowUp),
        TableMenuEntry(title: "Move Row Down", command: .moveRowDown),
        TableMenuEntry(title: "Move Column Left", command: .moveColumnLeft),
        TableMenuEntry(title: "Move Column Right", command: .moveColumnRight),
        .separator,
        TableMenuEntry(title: "Delete Row", command: .deleteRow),
        TableMenuEntry(title: "Delete Column", command: .deleteColumn),
        .separator,
        TableMenuEntry(title: "Header Row", command: .headerRow),
        TableMenuEntry(title: "Header Column", command: .headerColumn),
        TableMenuEntry(
            title: "Align Column",
            children: [
                TableMenuEntry(title: "Left", command: .align(.left)),
                TableMenuEntry(title: "Centre", command: .align(.center)),
                TableMenuEntry(title: "Right", command: .align(.right)),
            ]),
        TableMenuEntry(title: "Reset Column Widths", command: .resetWidths),
        .separator,
        TableMenuEntry(title: "Convert to Text", command: .convertToText),
        TableMenuEntry(title: "Delete Table", command: .deleteTable),
    ]

    /// The table menu as a menu of the system's, for the cell the caret
    /// is in: each item ticked when it is on, and greyed out when there is
    /// nothing for it to do.
    func tableContextMenu() -> NSMenu {
        func build(_ entries: [TableMenuEntry]) -> NSMenu {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for entry in entries {
                if entry.isSeparator {
                    menu.addItem(.separator())
                } else if let command = entry.command {
                    let item = ActionMenuItem(entry.title) { [weak self] in self?.perform(command) }
                    item.isEnabled = canPerform(command)
                    item.state = isOn(command) ? .on : .off
                    menu.addItem(item)
                } else {
                    let item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
                    item.submenu = build(entry.children)
                    menu.addItem(item)
                }
            }
            return menu
        }
        // Without Insert Table and the line under it: a table does not go
        // in a table.
        return build(Array(Self.tableMenu.dropFirst(2)))
    }

    // MARK: What can be done, and what is on

    /// The cell the caret is in, and where that is.
    private var caretCell: (id: String, range: Range<Int>, place: CellPlace)? {
        guard case .text(let id, let range) = selection, let place = document.cellPlace(of: id) else { return nil }
        return (id, range, place)
    }

    func canPerform(_ command: TableCommand) -> Bool {
        guard isEditable else { return false }
        if command == .insertTable {
            // Where there is a line to put it on, and not in a table.
            guard case .text(let id, _) = selection, let block = document.block(id) else { return false }
            return block.hasText && block.kind != .tableCell
        }
        guard let cell = caretCell, let size = document.tableSize(cell.place.table) else { return false }
        switch command {
        case .moveRowUp: return cell.place.row > 0
        case .moveRowDown: return cell.place.row < size.rows - 1
        case .moveColumnLeft: return cell.place.column > 0
        case .moveColumnRight: return cell.place.column < size.columns - 1
        case .resetWidths: return document.block(cell.place.table)?.table?.widths.contains { $0 != nil } ?? false
        default: return true
        }
    }

    func isOn(_ command: TableCommand) -> Bool {
        guard let context = tableContext else { return false }
        switch command {
        case .headerRow: return context.headerRow
        case .headerColumn: return context.headerColumn
        // Left is what a cell is when it says nothing.
        case .align(let align): return (context.align ?? .left) == align
        default: return false
        }
    }

    /// What the menu bar ticks: the switches of the table the caret is in.
    var tableContext: TableContext? {
        guard let cell = caretCell, let settings = document.block(cell.place.table)?.table else { return nil }
        return TableContext(
            headerRow: settings.headerRow, headerColumn: settings.headerColumn, align: document.block(cell.id)?.align)
    }

    /// Tell the host when the caret has gone into a table or out of one,
    /// or its table was changed. `always` is for an editor that has just
    /// taken the keyboard: whatever it said before, it is now the one the
    /// menu bar is about.
    func noteTableContext(always: Bool = false) {
        let context = tableContext
        guard always || saidTableContext != .some(context) else { return }
        saidTableContext = .some(context)
        host?.editor(self, tableContextChanged: context)
    }

    // MARK: Doing it

    func perform(_ command: TableCommand) {
        guard canPerform(command) else { return }
        if command == .insertTable {
            if case .text(let id, _) = selection { makeTable(at: id, clearing: nil) }
            return
        }
        guard let cell = caretCell, let size = document.tableSize(cell.place.table) else { return }
        let (table, row, column) = (cell.place.table, cell.place.row, cell.place.column)
        edit { document, ids in
            switch command {
            case .rowAbove: document.insertRow(in: table, at: row, ids: &ids)
            case .rowBelow: document.insertRow(in: table, at: row + 1, ids: &ids)
            case .columnLeft: document.insertColumn(in: table, at: column, ids: &ids)
            case .columnRight: document.insertColumn(in: table, at: column + 1, ids: &ids)
            case .moveRowUp: document.moveRow(in: table, from: row, to: row - 1)
            case .moveRowDown: document.moveRow(in: table, from: row, to: row + 1)
            case .moveColumnLeft: document.moveColumn(in: table, from: column, to: column - 1)
            case .moveColumnRight: document.moveColumn(in: table, from: column, to: column + 1)
            // The only row or column gone, there is no table.
            case .deleteRow where size.rows == 1, .deleteColumn where size.columns == 1, .deleteTable:
                return document.remove([table], ids: &ids)
            case .deleteRow: document.removeRow(in: table, at: row, ids: &ids)
            case .deleteColumn: document.removeColumn(in: table, at: column, ids: &ids)
            case .headerRow: document.setHeaderRow(!(document.block(table)?.table?.headerRow ?? false), in: table)
            case .headerColumn: document.setHeaderColumn(!(document.block(table)?.table?.headerColumn ?? false), in: table)
            case .align(let align): document.alignColumn(column, align == .left ? nil : align, in: table)
            case .resetWidths: document.setColumnWidths([], in: table)
            case .convertToText: return document.convertToText(table, ids: &ids)
            case .insertTable: return nil
            }
            // The caret stays in its cell. Its row or its column gone, it
            // goes to the cell that took the place.
            if document.cellPlace(of: cell.id) != nil { return .text(block: cell.id, range: cell.range) }
            guard let left = document.tableSize(table),
                let next = document.cell(in: table, row: min(row, left.rows - 1), column: min(column, left.columns - 1))
            else { return nil }
            return .caret(next.id, 0)
        }
    }

    /// Make a table at a block: in its place when it is an empty line, and
    /// otherwise below it. `clearing` is what was typed to ask for it.
    ///
    /// Its columns are given equal widths that fill the room the block
    /// had, and those are stored, so that nothing moves as it is typed in.
    func makeTable(at id: String, clearing range: Range<Int>?) {
        guard let block = document.block(id), block.hasText, block.kind != .tableCell else { return }
        let room = page.frame(of: id)?.width
        edit { document, ids in
            if let range { document.update(id) { $0.text.replace(range, with: RichText()) } }
            let chosen = document.turn(id, into: .table, ids: &ids)
            guard case .text(let first, _) = chosen, let place = document.cellPlace(of: first) else { return nil }
            if let room {
                let each = Double(((room - EditorTheme.tableControl) / 3).rounded(.down))
                if each >= Double(TableGeometry.minimum) { document.setColumnWidths([each, each, each], in: place.table) }
            }
            return chosen
        }
    }

    /// Add a row at the end of a table, or a column, from its buttons. The
    /// caret stays where it is.
    func addRow(to table: String) {
        edit { document, ids in
            guard let size = document.tableSize(table) else { return nil }
            document.insertRow(in: table, at: size.rows, ids: &ids)
            return nil
        }
    }

    func addColumn(to table: String) {
        edit { document, ids in
            guard let size = document.tableSize(table) else { return nil }
            document.insertColumn(in: table, at: size.columns, ids: &ids)
            return nil
        }
    }

    /// Set the widths of a table's columns, during a drag of an edge. The
    /// drag as a whole is one step to undo, begun with `beginUndoGroup`.
    func setTableWidths(_ table: String, _ widths: [Double]) {
        edit(undoable: false) { document, _ in
            document.setColumnWidths(widths.map { Optional($0) }, in: table)
            return nil
        }
    }
}
