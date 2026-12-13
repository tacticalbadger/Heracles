import Foundation

/// Where a cell is in its table.
public struct CellPlace: Equatable, Sendable {
    public var table: String
    public var row: Int
    public var column: Int

    public init(table: String, row: Int, column: Int) {
        self.table = table
        self.row = row
        self.column = column
    }
}

/// A step from one cell of a table to another.
public enum CellStep: Sendable {
    /// In reading order: along the row, then to the start of the next.
    case next, previous
    /// In the same column.
    case up, down
}

// What a table is asked, and what is done to one. A table is a block that
// holds rows, a row holds cells, and a cell has its text on it. The edits
// every block has are taught, in `EditorDocument+Editing.swift`, the rules
// that keep that shape. The edits a table has of its own are here.
extension EditorDocument {
    // MARK: Asking

    /// The table a block is, or is a row or a cell of.
    public func tableID(holding id: String) -> String? {
        guard let path = path(to: id) else { return nil }
        // Tables do not nest, so the first one on the way down is it.
        for length in 1...path.count {
            let ancestor = self[Array(path.prefix(length))]
            if ancestor.kind == .table { return ancestor.id }
        }
        return nil
    }

    /// Where a cell is in its table. `nil` for anything that is not a cell
    /// of a table.
    public func cellPlace(of id: String) -> CellPlace? {
        guard let path = path(to: id), path.count >= 3, self[path].kind == .tableCell else { return nil }
        let row = self[Array(path.dropLast())]
        let table = self[Array(path.dropLast(2))]
        guard row.kind == .tableRow, table.kind == .table else { return nil }
        return CellPlace(table: table.id, row: path[path.count - 2], column: path[path.count - 1])
    }

    /// The same blocks with every row and cell replaced by its table: a
    /// table is selected, removed and moved whole. Order is kept, and no
    /// block is named twice.
    public func whole(_ ids: [String]) -> [String] {
        guard !ids.isEmpty else { return [] }
        // Every row and cell there is, by the table it belongs to, found
        // in one walk however many blocks are asked about.
        var tables: [String: String] = [:]
        func walk(_ blocks: [Block]) {
            for block in blocks {
                if block.kind == .table {
                    for row in block.children {
                        tables[row.id] = block.id
                        for cell in row.children { tables[cell.id] = block.id }
                    }
                } else if !block.children.isEmpty {
                    walk(block.children)
                }
            }
        }
        walk(blocks)
        var seen: Set<String> = []
        return ids.map { tables[$0] ?? $0 }.filter { seen.insert($0).inserted }
    }

    /// The block to put something beside, given a block: for a row or a
    /// cell, its table. Nothing is ever put among the rows of a table.
    func outside(_ id: String) -> String {
        guard let kind = block(id)?.kind, kind == .tableRow || kind == .tableCell else { return id }
        return tableID(holding: id) ?? id
    }

    /// The caret's stops in or under some blocks, in order down the page,
    /// found in one walk of the note.
    public func stops(inside ids: [String]) -> [String] {
        let wanted = Set(ids)
        guard !wanted.isEmpty else { return [] }
        var found: [String] = []
        func walk(_ blocks: [Block], _ isInside: Bool) {
            for block in blocks {
                let isInside = isInside || wanted.contains(block.id)
                if isInside, !block.isContainer { found.append(block.id) }
                // What is folded away in a closed toggle is no stop.
                let shown = block.kind == .toggle && !block.isOpen ? Array(block.children.prefix(1)) : block.children
                if !shown.isEmpty { walk(shown, isInside) }
            }
        }
        walk(blocks, false)
        return found
    }

    // MARK: Text

    /// A table as tab-separated lines, which is what a spreadsheet takes
    /// as cells. A line break or a tab inside a cell would be read as the
    /// next row or cell, so each becomes a space.
    public static func tabSeparated(_ table: Block) -> String {
        table.children.map { row in
            row.children.map { cell in
                cell.text.string.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ")
            }.joined(separator: "\t")
        }.joined(separator: "\n")
    }

    /// A table as the lines of a Markdown table. Markdown has no table
    /// without a header, so the first row is written as one.
    static func markdownLines(_ table: Block) -> [String] {
        func line(_ cells: [String]) -> String { "| " + cells.joined(separator: " | ") + " |" }
        var lines: [String] = []
        for (index, row) in table.children.enumerated() {
            lines.append(line(row.children.map { cell in
                let text = cell.text.string.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: "<br>")
                return text.isEmpty ? " " : text
            }))
            if index == 0 {
                lines.append(line(row.children.map { cell in
                    switch cell.align {
                    case .left: ":---"
                    case .center: ":---:"
                    case .right: "---:"
                    case nil: "---"
                    }
                }))
            }
        }
        return lines
    }

    /// Blocks as one run of text, for pasting into a cell, which holds
    /// nothing else. Each block is a line, and a table's rows are lines
    /// with a tab between their cells. What has no text gives nothing.
    static func runOfText(_ blocks: [Block]) -> RichText {
        var lines: [RichText] = []
        func walk(_ blocks: [Block]) {
            for block in blocks {
                if block.kind == .table {
                    for row in block.children {
                        var line = RichText()
                        for (index, cell) in row.children.enumerated() {
                            if index > 0 { line += RichText("\t") }
                            line += cell.text
                        }
                        lines.append(line)
                    }
                    continue
                }
                if block.hasText { lines.append(block.kind == .code ? RichText(block.text.string) : block.text) }
                walk(block.children)
            }
        }
        walk(blocks)
        var run = RichText()
        for (index, line) in lines.enumerated() {
            if index > 0 { run += RichText("\n") }
            run += line
        }
        return run
    }

    // MARK: Making

    /// A table of empty cells: its first row a header row, and columns
    /// that size themselves.
    public static func newTable(rows: Int, columns: Int, ids: inout BlockIDs) -> Block {
        var table = Block(id: ids.make(), kind: .table)
        table.table = TableSettings(headerRow: true, headerColumn: false, widths: Array(repeating: nil, count: columns))
        for _ in 0..<max(rows, 1) {
            var row = Block(id: ids.make(), kind: .tableRow)
            for _ in 0..<max(columns, 1) { row.children.append(Block(id: ids.make(), kind: .tableCell)) }
            table.children.append(row)
        }
        var document = EditorDocument(blocks: [table])
        document.refreshTables()
        return document.blocks[0]
    }

    // MARK: Rows, columns and cells

    /// A table's rows, where `id` names a table.
    private func rows(of id: String) -> [Block]? {
        guard let table = block(id), table.kind == .table else { return nil }
        return table.children
    }

    public func tableSize(_ table: String) -> (rows: Int, columns: Int)? {
        rows(of: table).map { ($0.count, $0.first?.children.count ?? 0) }
    }

    public func cell(in table: String, row: Int, column: Int) -> Block? {
        guard let rows = rows(of: table), rows.indices.contains(row), rows[row].children.indices.contains(column) else { return nil }
        return rows[row].children[column]
    }

    /// The cell one step from another: the next and the one before in
    /// reading order, or the one above or below in the same column. `nil`
    /// at the table's edge.
    public func cell(from id: String, _ step: CellStep) -> Block? {
        guard let place = cellPlace(of: id), let size = tableSize(place.table) else { return nil }
        var (row, column) = (place.row, place.column)
        switch step {
        case .next:
            column += 1
            if column == size.columns { (row, column) = (row + 1, 0) }
        case .previous:
            column -= 1
            if column < 0 { (row, column) = (row - 1, size.columns - 1) }
        case .up: row -= 1
        case .down: row += 1
        }
        return cell(in: place.table, row: row, column: column)
    }

    /// Change a table's rows in place. False when `id` names no table.
    private mutating func changeRows(of id: String, _ change: (inout [Block], inout TableSettings) -> Bool) -> Bool {
        guard var table = block(id), table.kind == .table else { return false }
        var settings = table.table ?? TableSettings()
        guard change(&table.children, &settings) else { return false }
        table.table = settings
        update(id) { $0 = table }
        return true
    }

    /// Add a row of empty cells at a place, or at the end when the place
    /// is past it. Each cell is aligned as its column is.
    @discardableResult
    public mutating func insertRow(in table: String, at index: Int, ids: inout BlockIDs) -> Bool {
        var made = ids
        let changed = changeRows(of: table) { rows, _ in
            let index = min(max(index, 0), rows.count)
            // The row above says how the columns are aligned, or at the
            // top, the row that was first.
            let like = rows.isEmpty ? nil : rows[max(index - 1, 0)]
            var row = Block(id: made.make(), kind: .tableRow)
            for column in 0..<(rows.first?.children.count ?? 1) {
                var cell = Block(id: made.make(), kind: .tableCell)
                if let like, like.children.indices.contains(column) { cell.align = like.children[column].align }
                row.children.append(cell)
            }
            rows.insert(row, at: index)
            return true
        }
        ids = made
        if changed { refreshTables() }
        return changed
    }

    /// Add a column of empty cells at a place, or at the end. It takes the
    /// width of the column before it, when that has one.
    @discardableResult
    public mutating func insertColumn(in table: String, at index: Int, ids: inout BlockIDs) -> Bool {
        var made = ids
        let changed = changeRows(of: table) { rows, settings in
            let columns = rows.first?.children.count ?? 0
            let index = min(max(index, 0), columns)
            for row in rows.indices { rows[row].children.insert(Block(id: made.make(), kind: .tableCell), at: index) }
            var widths = settings.widths + Array(repeating: nil, count: max(columns - settings.widths.count, 0))
            let neighbour = widths.isEmpty ? nil : widths[max(index - 1, 0)]
            widths.insert(neighbour, at: min(index, widths.count))
            settings.widths = widths
            return true
        }
        ids = made
        if changed { refreshTables() }
        return changed
    }

    /// Remove a row. Removing the only one removes the table.
    @discardableResult
    public mutating func removeRow(in table: String, at index: Int, ids: inout BlockIDs) -> Bool {
        let changed = changeRows(of: table) { rows, _ in
            guard rows.indices.contains(index) else { return false }
            rows.remove(at: index)
            return true
        }
        if changed { normalize(ids: &ids) }
        return changed
    }

    /// Remove a column, and its width with it. Removing the only one
    /// removes the table.
    @discardableResult
    public mutating func removeColumn(in table: String, at index: Int, ids: inout BlockIDs) -> Bool {
        let changed = changeRows(of: table) { rows, settings in
            guard let first = rows.first, first.children.indices.contains(index) else { return false }
            for row in rows.indices where rows[row].children.indices.contains(index) { rows[row].children.remove(at: index) }
            if settings.widths.indices.contains(index) { settings.widths.remove(at: index) }
            return true
        }
        if changed { normalize(ids: &ids) }
        return changed
    }

    /// Move a row to another place among the rows. False, with nothing
    /// changed, when it is there already or either place is off the table.
    /// The header row is whichever row is first afterwards.
    @discardableResult
    public mutating func moveRow(in table: String, from: Int, to: Int) -> Bool {
        let changed = changeRows(of: table) { rows, _ in
            guard from != to, rows.indices.contains(from), rows.indices.contains(to) else { return false }
            rows.insert(rows.remove(at: from), at: to)
            return true
        }
        if changed { refreshTables() }
        return changed
    }

    /// Move a column, and its width with it, to another place.
    @discardableResult
    public mutating func moveColumn(in table: String, from: Int, to: Int) -> Bool {
        let changed = changeRows(of: table) { rows, settings in
            guard let columns = rows.first?.children.indices, from != to, columns.contains(from), columns.contains(to) else { return false }
            for row in rows.indices where rows[row].children.indices.contains(from) {
                let cell = rows[row].children.remove(at: from)
                rows[row].children.insert(cell, at: min(to, rows[row].children.count))
            }
            var widths = settings.widths + Array(repeating: nil, count: max(columns.count - settings.widths.count, 0))
            widths.insert(widths.remove(at: from), at: to)
            settings.widths = widths
            return true
        }
        if changed { refreshTables() }
        return changed
    }

    public mutating func setHeaderRow(_ on: Bool, in table: String) {
        update(table) { if $0.kind == .table { $0.table?.headerRow = on } }
        refreshTables()
    }

    public mutating func setHeaderColumn(_ on: Bool, in table: String) {
        update(table) { if $0.kind == .table { $0.table?.headerColumn = on } }
        refreshTables()
    }

    /// Align every cell of a column, or with `nil` let them say nothing.
    public mutating func alignColumn(_ column: Int, _ align: CellAlign?, in table: String) {
        _ = changeRows(of: table) { rows, _ in
            guard rows.first?.children.indices.contains(column) == true else { return false }
            for row in rows.indices where rows[row].children.indices.contains(column) { rows[row].children[column].align = align }
            return true
        }
    }

    /// Give the columns their widths, in points. One that is `nil`, or not
    /// given, sizes itself.
    public mutating func setColumnWidths(_ widths: [Double?], in table: String) {
        update(table) { if $0.kind == .table { $0.table?.widths = widths } }
        refreshTables()
    }

    /// Put a table's text where the table was: a paragraph for each cell
    /// that has any, row by row. A cell's paragraph keeps the cell's id, so
    /// a link to the cell still finds its words.
    public mutating func convertToText(_ table: String, ids: inout BlockIDs) -> EditorSelection? {
        guard let rows = rows(of: table), let path = path(to: table) else { return nil }
        var paragraphs = rows.flatMap(\.children).filter { !$0.text.isEmpty }.map { Block(id: $0.id, kind: .paragraph, text: $0.text) }
        if paragraphs.isEmpty { paragraphs = [Block(id: ids.make(), kind: .paragraph)] }
        withSiblings(of: path) { siblings, index in siblings.replaceSubrange(index...index, with: paragraphs) }
        normalize(ids: &ids)
        return .caret(paragraphs[0].id, 0)
    }

    // MARK: Keeping it whole

    /// Give every row of every table as many cells as its longest row has.
    mutating func padTables(ids: inout BlockIDs) {
        func pad(_ blocks: inout [Block], _ ids: inout BlockIDs) {
            for index in blocks.indices {
                if blocks[index].kind == .table {
                    let columns = blocks[index].children.map(\.children.count).max() ?? 0
                    for row in blocks[index].children.indices where blocks[index].children[row].children.count < columns {
                        while blocks[index].children[row].children.count < columns {
                            blocks[index].children[row].children.append(Block(id: ids.make(), kind: .tableCell))
                        }
                    }
                } else if !blocks[index].children.isEmpty {
                    pad(&blocks[index].children, &ids)
                }
            }
        }
        pad(&blocks, &ids)
    }
}
