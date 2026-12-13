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
