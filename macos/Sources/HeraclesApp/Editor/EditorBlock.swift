import Foundation

/// Makes ids for new blocks. Random in the app, in sequence in tests so that
/// a test can name the blocks an edit creates.
public struct BlockIDs: Sendable {
    private var prefix: String?
    private var count = 0

    /// Ids like the web editor made: lowercase UUIDs.
    public static var random: BlockIDs { BlockIDs(prefix: nil) }

    /// `n1`, `n2`, and so on.
    public static func sequential(prefix: String = "n") -> BlockIDs {
        BlockIDs(prefix: prefix)
    }

    private init(prefix: String?) {
        self.prefix = prefix
    }

    public mutating func make() -> String {
        guard let prefix else { return UUID().uuidString.lowercased() }
        count += 1
        return "\(prefix)\(count)"
    }
}

/// What a table is beyond its rows: its two header switches and the widths
/// its columns were given.
public struct TableSettings: Equatable, Sendable {
    /// The first row is a header row.
    public var headerRow = false
    /// The first cell of every row is a header.
    public var headerColumn = false
    /// One for each column, in points. `nil` for a column that sizes itself.
    public var widths: [Double?] = []

    public init(headerRow: Bool = false, headerColumn: Bool = false, widths: [Double?] = []) {
        self.headerRow = headerRow
        self.headerColumn = headerColumn
        self.widths = widths
    }
}

/// Where a cell's text sits. A cell that says nothing is aligned left.
public enum CellAlign: String, Sendable {
    case left, center, right
}

/// One block of a note.
///
/// The stored document nests lists the way HTML does: a list holds items,
/// an item holds a paragraph and then anything else. Here a list item is a
/// block of its own with its text on it and the rest as its children, and
/// the list around it is implied by its neighbours. That is the shape the
/// editor works in: every block is a row you can move.
public struct Block: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case paragraph, heading
        /// Items of a bullet list, a numbered list and a task list.
        case bullet, numbered, todo
        case code
        /// Blocks that hold other blocks and have no text of their own.
        case quote, callout, toggle
        /// A row of columns, and one column of it.
        case columns, column
        case divider, image
        /// A table, a row of it, and a cell of a row. A table holds rows
        /// and a row holds cells. A cell has its text on it, as a list item
        /// has, and holds nothing.
        case table, tableRow, tableCell
        /// A block this editor does not know. It is kept as stored.
        case unknown
    }

    /// The block's id. Links to a block use it. Rows, columns and unknown
    /// blocks have no stored id, and theirs lasts only while the note is open.
    public var id: String
    public var kind: Kind
    /// The block's text. Empty for blocks that have none.
    public var text: RichText
    public var children: [Block]
    /// Attributes as stored, apart from the id: a heading's level, a task's
    /// state, and any this editor does not know.
    public var attrs: [String: JSONValue]
    /// For a list item, the id of the stored paragraph that holds its text.
    public var paragraphID: String?
    /// True for an item that begins a list of its own although the block
    /// before it is an item of the same kind.
    public var startsList: Bool
    /// The stored attributes of the list an item begins, such as the number
    /// a numbered list starts from. Only the first item's are used.
    public var listAttrs: [String: JSONValue]
    /// An unknown block, as stored.
    public var raw: JSONValue?
    /// A table's header switches and column widths. `nil` on anything else.
    public var table: TableSettings?
    /// True for a cell its table's switches make a header. Not stored:
    /// `refreshTables` works it out from where the cell is.
    public var isHeader = false

    public init(
        id: String, kind: Kind, text: RichText = RichText(), children: [Block] = [],
        attrs: [String: JSONValue] = [:], paragraphID: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.children = children
        self.attrs = attrs
        self.paragraphID = paragraphID
        startsList = false
        listAttrs = [:]
        raw = nil
        table = kind == .table ? TableSettings() : nil
    }

    // MARK: What kind of block

    public var isListItem: Bool { kind == .bullet || kind == .numbered || kind == .todo }
    /// True for blocks whose text the user types into.
    public var hasText: Bool {
        kind == .paragraph || kind == .heading || isListItem || kind == .code || kind == .tableCell
    }
    /// True for blocks that only hold other blocks.
    public var isContainer: Bool {
        kind == .quote || kind == .callout || kind == .toggle || kind == .columns || kind == .column || kind == .table
            || kind == .tableRow
    }
    /// True for a table and for the rows and cells of one.
    public var isTablePart: Bool { kind == .table || kind == .tableRow || kind == .tableCell }
    /// True for blocks that may have children at all.
    public var holdsBlocks: Bool { isListItem || isContainer }

    // MARK: Attributes by name

    /// A heading's level, 1 to 6.
    public var level: Int {
        get { min(max(attrs["level"]?.intValue ?? 1, 1), 6) }
        set { attrs["level"] = .number(Double(min(max(newValue, 1), 6))) }
    }

    public var isChecked: Bool {
        get { attrs["checked"]?.boolValue ?? false }
        set { attrs["checked"] = .bool(newValue) }
    }

    public var language: String {
        get { attrs["language"]?.stringValue ?? "plaintext" }
        set { attrs["language"] = .string(newValue) }
    }

    public var emoji: String {
        get { attrs["emoji"]?.stringValue ?? "💡" }
        set { attrs["emoji"] = .string(newValue) }
    }

    /// Whether a toggle shows more than its first block.
    public var isOpen: Bool {
        get { attrs["open"]?.boolValue ?? true }
        set { attrs["open"] = .bool(newValue) }
    }

    /// A column's share of its row, as a weight. Equal weights are equal widths.
    public var width: Double {
        get {
            let stored = attrs["width"]?.doubleValue ?? 1
            return stored > 0 ? stored : 1
        }
        set { attrs["width"] = .number(newValue) }
    }

    public var imageSource: String? { attrs["src"]?.stringValue }

    /// Where a cell's text sits, when it says.
    public var align: CellAlign? {
        get { attrs["align"]?.stringValue.flatMap(CellAlign.init(rawValue:)) }
        set { attrs["align"] = newValue.map { .string($0.rawValue) } }
    }
}

/// A note's content as the editor holds it: a tree of blocks.
public struct EditorDocument: Equatable, Sendable {
    public var blocks: [Block]

    public init(blocks: [Block]) {
        self.blocks = blocks
    }

    /// Bring every table in step with its switches: each cell knows whether
    /// it is a header, and there is a width, or none, for each column.
    public mutating func refreshTables() {
        func refresh(_ blocks: inout [Block]) {
            for index in blocks.indices {
                if blocks[index].kind == .table {
                    var settings = blocks[index].table ?? TableSettings()
                    let columns = blocks[index].children.map(\.children.count).max() ?? 0
                    if settings.widths.count != columns {
                        settings.widths = Array(settings.widths.prefix(columns))
                        settings.widths += Array(repeating: nil, count: columns - settings.widths.count)
                    }
                    blocks[index].table = settings
                    for row in blocks[index].children.indices {
                        for column in blocks[index].children[row].children.indices {
                            let isHeader = (row == 0 && settings.headerRow) || (column == 0 && settings.headerColumn)
                            if blocks[index].children[row].children[column].isHeader != isHeader {
                                blocks[index].children[row].children[column].isHeader = isHeader
                            }
                        }
                    }
                } else if !blocks[index].children.isEmpty {
                    refresh(&blocks[index].children)
                }
            }
        }
        refresh(&blocks)
    }
}

// MARK: - Reading and writing the stored document

private let listTypes: [String: Block.Kind] = ["bulletList": .bullet, "orderedList": .numbered, "taskList": .todo]

extension EditorDocument {
    /// Read a stored document. `nil` when the text is not one.
    ///
    /// Every block ends up with an id of its own: a block stored without one
    /// is given one, and so is the second block to carry the same id.
    public init?(json: String, ids: inout BlockIDs) {
        guard let root = JSONValue(text: json), root["type"]?.stringValue == "doc" else { return nil }
        var reader = Reader(ids: ids)
        blocks = reader.blocks(root["content"]?.arrayValue ?? [])
        if blocks.isEmpty {
            blocks = [Block(id: reader.ids.make(), kind: .paragraph)]
        }
        ids = reader.ids
    }

    /// The document to store.
    public var json: String {
        JSONValue.object(["type": .string("doc"), "content": .array(Self.nodes(blocks))]).text
    }

    /// Blocks as the nodes of a stored document.
    static func nodes(_ blocks: [Block]) -> [JSONValue] {
        var nodes: [JSONValue] = []
        var index = 0
        while index < blocks.count {
            let block = blocks[index]
            guard block.isListItem else {
                nodes.append(node(block))
                index += 1
                continue
            }
            // Items of one kind in a row are one list, until an item says
            // it begins another.
            var items = [item(block)]
            index += 1
            while index < blocks.count, blocks[index].kind == block.kind, !blocks[index].startsList {
                items.append(item(blocks[index]))
                index += 1
            }
            let type = listTypes.first { $0.value == block.kind }!.key
            var list: [String: JSONValue] = ["type": .string(type), "content": .array(items)]
            if !block.listAttrs.isEmpty { list["attrs"] = .object(block.listAttrs) }
            nodes.append(.object(list))
        }
        return nodes
    }

    private static func item(_ block: Block) -> JSONValue {
        var paragraph: [String: JSONValue] = ["type": .string("paragraph")]
        if let id = block.paragraphID { paragraph["attrs"] = .object(["blockId": .string(id)]) }
        let inline = block.text.inlineJSON
        if !inline.isEmpty { paragraph["content"] = .array(inline) }
        var attrs = block.attrs
        attrs["blockId"] = .string(block.id)
        if block.kind == .todo, attrs["checked"] == nil { attrs["checked"] = .bool(false) }
        return .object([
            "type": .string(block.kind == .todo ? "taskItem" : "listItem"),
            "attrs": .object(attrs),
            "content": .array([.object(paragraph)] + nodes(block.children)),
        ])
    }

    private static func node(_ block: Block) -> JSONValue {
        var attrs = block.attrs
        var node: [String: JSONValue] = [:]
        switch block.kind {
        case .paragraph, .heading:
            node["type"] = .string(block.kind == .heading ? "heading" : "paragraph")
            attrs["blockId"] = .string(block.id)
            let inline = block.text.inlineJSON
            if !inline.isEmpty { node["content"] = .array(inline) }
        case .code:
            node["type"] = .string("codeMirrorBlock")
            attrs["blockId"] = .string(block.id)
            attrs["language"] = .string(block.language)
            attrs["code"] = .string(block.text.string)
        case .quote, .callout, .toggle:
            let types: [Block.Kind: String] = [.quote: "blockquote", .callout: "calloutBlock", .toggle: "toggleBlock"]
            node["type"] = .string(types[block.kind]!)
            attrs["blockId"] = .string(block.id)
            // These must hold at least one block to be a valid document.
            let inside = nodes(block.children)
            node["content"] = .array(inside.isEmpty ? [.object(["type": .string("paragraph")])] : inside)
        case .columns:
            node["type"] = .string("columnBlock")
            node["content"] = .array(nodes(block.children))
        case .column:
            node["type"] = .string("column")
            node["content"] = .array(nodes(block.children))
        case .divider:
            node["type"] = .string("horizontalRule")
            attrs["blockId"] = .string(block.id)
        case .image:
            node["type"] = .string("image")
            attrs["blockId"] = .string(block.id)
        case .table:
            return table(block)
        case .tableRow:
            // Only ever written by its table. Alone it is nothing.
            return .object(["type": .string("paragraph")])
        case .tableCell:
            // Outside a table a cell is its text.
            node["type"] = .string("paragraph")
            attrs = ["blockId": .string(block.id)]
            let inline = block.text.inlineJSON
            if !inline.isEmpty { node["content"] = .array(inline) }
        case .unknown:
            return block.raw ?? .object(["type": .string("paragraph")])
        case .bullet, .numbered, .todo:
            // Written by `nodes`, which knows the list around them.
            return item(block)
        }
        if !attrs.isEmpty { node["attrs"] = .object(attrs) }
        return .object(node)
    }
}

extension EditorDocument {
    /// A table as its stored node. Which cells are headers comes from the
    /// table's two switches and each cell's place, and a column's width is
    /// written on every cell of the column. A cell's attributes are written
    /// only when they say something: a sheet is thousands of cells.
    private static func table(_ block: Block) -> JSONValue {
        let settings = block.table ?? TableSettings()
        let rows: [JSONValue] = block.children.enumerated().map { rowIndex, row in
            let cells: [JSONValue] = row.children.enumerated().map { columnIndex, cell in
                var attrs = cell.attrs
                if columnIndex < settings.widths.count, let width = settings.widths[columnIndex] {
                    attrs["colwidth"] = .array([.number(width)])
                }
                var paragraph: [String: JSONValue] = ["type": .string("paragraph"), "attrs": .object(["blockId": .string(cell.id)])]
                let inline = cell.text.inlineJSON
                if !inline.isEmpty { paragraph["content"] = .array(inline) }
                let isHeader = (rowIndex == 0 && settings.headerRow) || (columnIndex == 0 && settings.headerColumn)
                var node: [String: JSONValue] = [
                    "type": .string(isHeader ? "tableHeader" : "tableCell"), "content": .array([.object(paragraph)]),
                ]
                if !attrs.isEmpty { node["attrs"] = .object(attrs) }
                return .object(node)
            }
            var node: [String: JSONValue] = ["type": .string("tableRow"), "content": .array(cells)]
            if !row.attrs.isEmpty { node["attrs"] = .object(row.attrs) }
            return .object(node)
        }
        var attrs = block.attrs
        attrs["blockId"] = .string(block.id)
        return .object(["type": .string("table"), "attrs": .object(attrs), "content": .array(rows)])
    }
}

private struct Reader {
    var ids: BlockIDs
    private var seen: Set<String> = []

    init(ids: BlockIDs) {
        self.ids = ids
    }

    /// The id stored on a node, or a new one when it has none or when an
    /// earlier block already has it.
    private mutating func id(_ attrs: [String: JSONValue]) -> String {
        if let stored = attrs["blockId"]?.stringValue, !stored.isEmpty, seen.insert(stored).inserted {
            return stored
        }
        var made = ids.make()
        while !seen.insert(made).inserted { made = ids.make() }
        return made
    }

    mutating func blocks(_ nodes: [JSONValue]) -> [Block] {
        var blocks: [Block] = []
        for node in nodes {
            let type = node["type"]?.stringValue ?? ""
            if let kind = listTypes[type] {
                let attrs = node["attrs"]?.objectValue ?? [:]
                for (index, itemNode) in (node["content"]?.arrayValue ?? []).enumerated() {
                    var block = item(itemNode, kind: kind)
                    if index == 0 {
                        block.listAttrs = attrs
                        block.startsList = blocks.last?.kind == kind
                    }
                    blocks.append(block)
                }
            } else {
                blocks.append(block(node, type: type))
            }
        }
        return blocks
    }

    private mutating func item(_ node: JSONValue, kind: Block.Kind) -> Block {
        var attrs = node["attrs"]?.objectValue ?? [:]
        var block = Block(id: id(attrs), kind: kind)
        attrs["blockId"] = nil
        block.attrs = attrs
        var content = node["content"]?.arrayValue ?? []
        // An item's text is its first paragraph. Whatever follows is nested in it.
        if let first = content.first, first["type"]?.stringValue == "paragraph" {
            block.text = RichText(inline: first["content"]?.arrayValue ?? [])
            block.paragraphID = id(first["attrs"]?.objectValue ?? [:])
            content.removeFirst()
        } else {
            block.paragraphID = id([:])
        }
        block.children = blocks(content)
        return block
    }

    private mutating func block(_ node: JSONValue, type: String) -> Block {
        var attrs = node["attrs"]?.objectValue ?? [:]
        let content = node["content"]?.arrayValue ?? []
        let kinds: [String: Block.Kind] = [
            "paragraph": .paragraph, "heading": .heading, "blockquote": .quote, "calloutBlock": .callout,
            "toggleBlock": .toggle, "columnBlock": .columns, "column": .column, "horizontalRule": .divider,
            "codeMirrorBlock": .code, "image": .image,
        ]
        if type == "table", Self.isTableOfText(node) { return table(node) }
        guard let kind = kinds[type] else {
            var block = Block(id: id(attrs), kind: .unknown)
            block.raw = node
            return block
        }
        var block = Block(id: id(attrs), kind: kind)
        attrs["blockId"] = nil
        switch kind {
        case .paragraph, .heading:
            block.text = RichText(inline: content)
        case .code:
            block.text = RichText(attrs["code"]?.stringValue ?? "")
            attrs["code"] = nil
        case .quote, .callout, .toggle, .columns, .column:
            block.children = blocks(content)
        default:
            break
        }
        block.attrs = attrs
        return block
    }

    /// True for a table this editor can hold: rows of cells, none merged,
    /// each holding paragraphs and nothing else. Any other table was made
    /// by something that knows more, and is kept as stored.
    private static func isTableOfText(_ node: JSONValue) -> Bool {
        guard let rows = node["content"]?.arrayValue, !rows.isEmpty else { return false }
        return rows.allSatisfy { row in
            guard row["type"]?.stringValue == "tableRow", let cells = row["content"]?.arrayValue, !cells.isEmpty else { return false }
            return cells.allSatisfy { cell in
                guard let type = cell["type"]?.stringValue, type == "tableCell" || type == "tableHeader" else { return false }
                let spans = ["colspan", "rowspan"].compactMap { cell["attrs"]?[$0] }.filter { $0 != .null }
                guard spans.allSatisfy({ $0.intValue == 1 }) else { return false }
                return (cell["content"]?.arrayValue ?? []).allSatisfy { $0["type"]?.stringValue == "paragraph" }
            }
        }
    }

    private mutating func table(_ node: JSONValue) -> Block {
        var attrs = node["attrs"]?.objectValue ?? [:]
        var table = Block(id: id(attrs), kind: .table)
        attrs["blockId"] = nil
        table.attrs = attrs

        var widths: [Double?] = []
        // Which cells were stored as headers, row by row.
        var headers: [[Bool]] = []
        for (rowIndex, rowNode) in (node["content"]?.arrayValue ?? []).enumerated() {
            var row = Block(id: id([:]), kind: .tableRow)
            row.attrs = rowNode["attrs"]?.objectValue ?? [:]
            var rowHeaders: [Bool] = []
            for cellNode in rowNode["content"]?.arrayValue ?? [] {
                var cellAttrs = cellNode["attrs"]?.objectValue ?? [:]
                let paragraphs = cellNode["content"]?.arrayValue ?? []
                // A cell is known by the id of its paragraph, so a link to
                // the paragraph is a link to the cell.
                var cell = Block(id: id(paragraphs.first?["attrs"]?.objectValue ?? [:]), kind: .tableCell)
                for (index, paragraph) in paragraphs.enumerated() {
                    if index > 0 { cell.text += RichText("\n") }
                    cell.text += RichText(inline: paragraph["content"]?.arrayValue ?? [])
                }
                if rowIndex == 0 {
                    let width = cellAttrs["colwidth"]?.arrayValue?.first?.doubleValue
                    widths.append(width.flatMap { $0 > 0 ? $0 : nil })
                }
                for name in ["colwidth", "colspan", "rowspan"] { cellAttrs[name] = nil }
                cell.attrs = cellAttrs
                rowHeaders.append(cellNode["type"]?.stringValue == "tableHeader")
                row.children.append(cell)
            }
            headers.append(rowHeaders)
            table.children.append(row)
        }

        // Every row is as long as the longest.
        let columns = table.children.map(\.children.count).max() ?? 0
        for index in table.children.indices {
            while table.children[index].children.count < columns {
                table.children[index].children.append(Block(id: id([:]), kind: .tableCell))
            }
        }
        // A header row is one whose every cell was a header. A header
        // column needs more than one row to be told from a header row.
        let headerRow = headers.first?.allSatisfy { $0 } ?? false
        let headerColumn = headers.count > 1 && headers.allSatisfy { $0.first == true }
        table.table = TableSettings(headerRow: headerRow, headerColumn: headerColumn, widths: widths)
        var document = EditorDocument(blocks: [table])
        document.refreshTables()
        return document.blocks[0]
    }
}
