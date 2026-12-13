import AppKit

/// The view of a table.
///
/// A table is blocks in the note like any other: rows in it, cells in them,
/// each cell with its text. But its rows and cells have no views. A sheet
/// is thousands of cells, and a view to each, with a text view inside, is
/// more than a page can lay out after every key. So this one view draws
/// every cell, and keeps one text view, which it puts over the cell that is
/// being typed in. The page asks it for the text view and the frame of a
/// cell wherever it would ask a block's own view.
@MainActor
final class TableBlockView: BlockView {
    /// Scrolls a table wider than the page sideways, and nothing else.
    let scroll = SidewaysScrollView()
    let grid = TableGridView()
    /// Under the table: adds a row at its end. At its right: adds a
    /// column. Both show while the pointer is over the table or the caret
    /// is in it.
    let addRow = TableBlockView.addButton("Add a row")
    let addColumn = TableBlockView.addButton("Add a column")
    private var isPointerInside = false
    private var isCaretInside = false

    required init(block: Block, editor: BlockEditorController) {
        super.init(block: block, editor: editor)
        grid.table = self
        scroll.documentView = grid
        addSubview(scroll)
        for (button, action) in [(addRow, #selector(addRowPressed)), (addColumn, #selector(addColumnPressed))] {
            button.target = self
            button.action = action
            button.isHidden = true
            addSubview(button)
        }
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    private static func addButton(_ says: String) -> NSButton {
        let button = NSButton(title: "", target: nil, action: nil)
        button.isBordered = false
        button.image = NSImage(systemSymbolName: "plus", accessibilityDescription: says)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        button.imagePosition = .imageOnly
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = says
        button.setAccessibilityLabel(says)
        button.wantsLayer = true
        button.layer?.cornerRadius = 4
        return button
    }

    @objc private func addRowPressed() {
        editor?.addRow(to: block.id)
    }

    @objc private func addColumnPressed() {
        editor?.addColumn(to: block.id)
    }

    override func mouseEntered(with event: NSEvent) {
        isPointerInside = true
        updateControls()
    }

    override func mouseExited(with event: NSEvent) {
        isPointerInside = false
        updateControls()
    }

    /// The keyboard went to a text view, or to none.
    func caretMoved(to textView: BlockTextView?) {
        isCaretInside = textView != nil && textView === grid.editingView
        updateControls()
    }

    private func updateControls() {
        let shown = isEditable && (isPointerInside || isCaretInside)
        for button in [addRow, addColumn] where button.isHidden == shown {
            button.isHidden = !shown
            // A colour that follows the appearance has to be read again
            // each time it is given to a layer.
            button.layer?.backgroundColor = EditorTheme.panelColor.cgColor
        }
    }

    /// The width of each column as it is laid out.
    var columnWidths: [CGFloat] { grid.columnWidths }
    var rowHeights: [CGFloat] { grid.rowHeights }
    /// How many times a cell's height has been worked out by laying its
    /// text out. Typing in a cell works out that cell's and no other.
    var heightsMeasured: Int { grid.heightsMeasured }

    /// True once a cell has been typed in since the table was last shown.
    /// What was typed went into the note and into the grid, but not into
    /// this view's own copy of the table, so the next table it is given
    /// may equal that copy and still not be what the grid shows: an undo
    /// gives back exactly the table from before the typing.
    private var typedInSinceShown = false

    override func configure(_ block: Block, ordinal: Int) {
        let isNew = grid.isUnset || typedInSinceShown || block != self.block
        super.configure(block, ordinal: ordinal)
        if isNew || grid.isEditable != isEditable {
            grid.show(block, editable: isEditable)
            typedInSinceShown = false
        }
        updateControls()
    }

    override func layout(width: CGFloat) -> CGFloat {
        // Room is kept at the right and underneath for the buttons that
        // add a column and a row.
        let room = max(width - EditorTheme.tableControl, 40)
        let size = grid.layOut(available: room)
        // A scroll bar that is always drawn takes room of its own.
        // The grid is a point wider than its columns, for its last line.
        let needsBar = size.width > room + 1 && scroll.scrollerStyle == .legacy
        let bar = needsBar ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        scroll.frame = NSRect(x: 0, y: 0, width: min(size.width, room + 1), height: size.height + bar)
        let control = EditorTheme.tableControl - 5
        addRow.frame = NSRect(x: 0, y: scroll.frame.maxY + 3, width: scroll.frame.width, height: control)
        addColumn.frame = NSRect(x: scroll.frame.maxX + 3, y: 0, width: control, height: size.height)
        return size.height + bar + EditorTheme.tableControl
    }

    override var firstLineHeight: CGFloat { (grid.rowHeights.first ?? 22) }

    /// The text view, put over a cell. `nil` when the table has no such cell.
    func textView(forCell id: String) -> BlockTextView? {
        grid.textView(forCell: id)
    }

    /// A cell's frame, in this view's coordinates.
    func frame(ofCell id: String) -> NSRect? {
        grid.frame(ofCell: id).map { grid.convert($0, to: self) }
    }

    /// The cell nearest a point in this view's coordinates.
    func cellID(at point: NSPoint) -> String? {
        grid.cellID(at: convert(point, to: grid))
    }

    /// The column nearest a place across this view.
    func column(nearestTo x: CGFloat) -> Int {
        grid.column(at: convert(NSPoint(x: x, y: 0), to: grid).x)
    }

    /// Put the text view over the cell at a point, as a click there does.
    func activateCell(at point: NSPoint) -> BlockTextView? {
        cellID(at: point).flatMap(textView(forCell:))
    }

    /// Take in what was just typed into a cell.
    func noteShown(_ cell: Block) {
        typedInSinceShown = true
        grid.noteShown(cell)
    }

    // MARK: The edges of the columns

    /// The column whose right edge is within three points of a point in
    /// this view's coordinates: the one a drag there makes wider or
    /// narrower. `nil` anywhere else, and in a note that cannot be edited.
    func columnEdge(at point: NSPoint) -> Int? {
        isEditable ? grid.columnEdge(at: convert(point, to: grid).x) : nil
    }

    /// Make a column wider or narrower by a distance, from the widths
    /// there were when the drag began. Every column's width is stored as
    /// it then is, so that the table stops sizing itself.
    func resizeColumn(_ index: Int, by distance: CGFloat, from start: [CGFloat]) {
        guard start.indices.contains(index) else { return }
        var widths = start
        widths[index] = max((start[index] + distance).rounded(), TableGeometry.leastStored)
        editor?.setTableWidths(block.id, widths.map(Double.init))
    }

    /// Scroll sideways until a cell is in sight.
    func reveal(_ cell: String) {
        guard let frame = grid.frame(ofCell: cell) else { return }
        grid.scrollToVisible(frame)
    }

    /// A click on the table that is not on a cell selects the table.
    override func mouseDown(with event: NSEvent) {
        selectOnClick(event)
    }
}

/// A scroll view that scrolls sideways only. A scroll that is more up or
/// down than across is the page's, and is handed on to it: a scroll view
/// inside another otherwise swallows it.
final class SidewaysScrollView: NSScrollView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        hasHorizontalScroller = true
        hasVerticalScroller = false
        autohidesScrollers = true
        drawsBackground = false
        borderType = .noBorder
        verticalScrollElasticity = .none
        usesPredominantAxisScrolling = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func scrollWheel(with event: NSEvent) {
        let fits = (documentView?.frame.width ?? 0) <= contentSize.width
        if fits || abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
            nextResponder?.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }
}

/// The cells of a table, drawn.
@MainActor
final class TableGridView: NSView {
    /// A cell as it is shown: its block, the text made from it, and what
    /// was worked out about that text.
    private struct Shown {
        var block: Block
        var text: NSAttributedString
        /// The text as it is drawn: a link looks like one.
        var drawn: NSAttributedString
        /// The width its longest line needs.
        var natural: CGFloat
        /// The width its height was worked out for, or less than nothing
        /// when it has not been.
        var measuredWidth: CGFloat = -1
        var height: CGFloat = 0
    }

    weak var table: TableBlockView?
    /// The ids of the cells, row by row.
    private var rows: [[String]] = []
    private var cells: [String: Shown] = [:]
    private var settings = TableSettings()
    private(set) var columnWidths: [CGFloat] = []
    private(set) var rowHeights: [CGFloat] = []
    /// Where each column and each row starts, and where the last ends.
    private var columnEdges: [CGFloat] = [0]
    private var rowEdges: [CGFloat] = [0]
    private let layout = CellTextLayout()
    /// The height of one line in each font, worked out once.
    private var lineHeights: [NSFont: CGFloat] = [:]
    private(set) var heightsMeasured = 0
    /// The text view, once a cell has been chosen, and the cell it is over.
    private var editing: BlockTextView?
    private(set) var editingCell: String?
    var editingView: BlockTextView? { editing }
    private(set) var isEditable = true
    /// True until a table has been shown.
    private(set) var isUnset = true

    override var isFlipped: Bool { true }

    // MARK: What is shown

    func show(_ block: Block, editable: Bool) {
        isUnset = false
        isEditable = editable
        settings = block.table ?? TableSettings()
        rows = block.children.map { $0.children.map(\.id) }
        var kept: [String: Shown] = [:]
        for cell in block.children.flatMap(\.children) {
            // A cell that has not changed keeps what was worked out for it.
            if let known = cells[cell.id], known.block == cell {
                kept[cell.id] = known
            } else {
                kept[cell.id] = shown(cell)
            }
        }
        cells = kept

        if let editing, let id = editingCell {
            if let cell = cells[id] {
                editing.configure(isCode: false, editable: editable)
                // Written to only when the model's text is not what the
                // view already shows. While it is typed in, it always is.
                if EditorTheme.richText(from: editing.attributedString()) != cell.block.text || !editing.attributedString().isEqual(to: cell.text) {
                    write(cell.text, to: editing, keepingSelection: true)
                }
            } else {
                // Its cell is gone: an undo, a row removed, the note saved
                // elsewhere without it. The keyboard does not stay in a
                // text view that is over nothing.
                editingCell = nil
                editing.blockID = ""
                if let window, window.firstResponder === editing { window.makeFirstResponder(table?.editor?.page) }
                editing.isHidden = true
            }
        }
        setAccessibilityRole(.table)
        setAccessibilityLabel("Table, \(rows.count) rows, \(rows.first?.count ?? 0) columns")
        needsDisplay = true
    }

    private func shown(_ cell: Block) -> Shown {
        let text = EditorTheme.attributedString(for: cell)
        // A text view draws a link in the link colour, underlined. The same
        // text drawn here has to be told to.
        let drawn = NSMutableAttributedString(attributedString: text)
        text.enumerateAttribute(.link, in: NSRange(location: 0, length: text.length)) { link, range, _ in
            guard link != nil else { return }
            drawn.addAttributes([.foregroundColor: NSColor.linkColor, .underlineStyle: NSUnderlineStyle.single.rawValue], range: range)
        }
        return Shown(block: cell, text: text, drawn: drawn, natural: layout.naturalWidth(of: text))
    }

    /// Take in what was just typed into a cell: its text is now this, and
    /// its height has to be worked out again. No other cell is touched.
    func noteShown(_ cell: Block) {
        guard cells[cell.id] != nil else { return }
        cells[cell.id] = shown(cell)
    }

    private func write(_ text: NSAttributedString, to view: BlockTextView, keepingSelection: Bool) {
        let work = {
            let selected = view.selectedRange()
            view.textStorage?.setAttributedString(text)
            let range = keepingSelection && selected.upperBound <= text.length ? selected : NSRange(location: 0, length: 0)
            view.setSelectedRange(range)
        }
        if let editor = table?.editor { editor.withoutTextCallbacks(work) } else { work() }
    }

    // MARK: Layout

    /// Work out the columns' widths and the rows' heights for the room
    /// there is, and take that size. Only a cell whose text or whose
    /// column's width changed is measured.
    func layOut(available: CGFloat) -> NSSize {
        let padding = EditorTheme.cellPadding
        let columns = rows.map(\.count).max() ?? 0
        var natural = [CGFloat](repeating: 0, count: columns)
        for row in rows {
            for (column, id) in row.enumerated() {
                natural[column] = max(natural[column], (cells[id]?.natural ?? 0) + padding.width * 2 + 1)
            }
        }
        let widths = TableGeometry.columnWidths(stored: settings.widths, natural: natural, available: available)

        var heights: [CGFloat] = []
        for row in rows {
            var tallest: CGFloat = 0
            for (column, id) in row.enumerated() {
                let room = max(widths[column] - padding.width * 2, 10)
                if var cell = cells[id] {
                    if cell.measuredWidth != room {
                        cell.height = height(of: cell, width: room)
                        cell.measuredWidth = room
                        cells[id] = cell
                    }
                    tallest = max(tallest, cell.height)
                }
            }
            heights.append(tallest + padding.height * 2)
        }

        if widths != columnWidths || heights != rowHeights {
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
        columnWidths = widths
        rowHeights = heights
        columnEdges = widths.reduce(into: [0]) { $0.append($0[$0.count - 1] + $1) }
        rowEdges = heights.reduce(into: [0]) { $0.append($0[$0.count - 1] + $1) }
        // One point more, for the last line across and the last line down.
        let size = NSSize(width: columnEdges[columnEdges.count - 1] + 1, height: rowEdges[rowEdges.count - 1] + 1)
        if frame.size != size { setFrameSize(size) }
        if let editing, let id = editingCell, let room = textFrame(ofCell: id), editing.frame != room {
            editing.frame = room
        }
        return size
    }

    /// The height a cell's text needs. Plain text on one line, which is
    /// most of a sheet, is as tall as a line of its font and needs no
    /// laying out. Anything else is laid out.
    private func height(of cell: Shown, width: CGFloat) -> CGFloat {
        let text = cell.text
        var whole = NSRange()
        let font = text.length > 0 ? text.attribute(.font, at: 0, longestEffectiveRange: &whole, in: NSRange(location: 0, length: text.length)) as? NSFont : nil
        let isPlainLine = text.length > 0 && whole.length == text.length && cell.natural <= width
            && text.string.utf8.allSatisfy { $0 < 0x80 && $0 != 0x0A }
        guard isPlainLine, let font else {
            heightsMeasured += 1
            return layout.height(of: text, width: width)
        }
        if let known = lineHeights[font] { return known }
        var attributes = text.attributes(at: 0, effectiveRange: nil)
        attributes[.link] = nil
        let line = layout.height(of: NSAttributedString(string: "x", attributes: attributes), width: 1_000)
        lineHeights[font] = line
        return line
    }

    // MARK: Where things are

    private func place(of id: String) -> (row: Int, column: Int)? {
        for (row, ids) in rows.enumerated() {
            if let column = ids.firstIndex(of: id) { return (row, column) }
        }
        return nil
    }

    /// A cell's frame, in this view's coordinates.
    func frame(ofCell id: String) -> NSRect? {
        guard let place = place(of: id), place.column + 1 < columnEdges.count, place.row + 1 < rowEdges.count else { return nil }
        return NSRect(
            x: columnEdges[place.column], y: rowEdges[place.row], width: columnWidths[place.column], height: rowHeights[place.row])
    }

    /// Where a cell's text is: its frame less the room around the text.
    private func textFrame(ofCell id: String) -> NSRect? {
        frame(ofCell: id).map { $0.insetBy(dx: EditorTheme.cellPadding.width, dy: EditorTheme.cellPadding.height) }
    }

    /// The index of the last edge at or before a place, among the starts
    /// of rows or of columns. A place before the first or past the last is
    /// in the first or the last.
    private func index(at place: CGFloat, in edges: [CGFloat]) -> Int {
        let count = edges.count - 1
        guard count > 0 else { return 0 }
        var low = 0
        var high = count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if edges[middle] <= place { low = middle } else { high = middle - 1 }
        }
        return low
    }

    func column(at x: CGFloat) -> Int { index(at: x, in: columnEdges) }

    /// The column whose right edge is within three points of a place across.
    func columnEdge(at x: CGFloat) -> Int? {
        columnEdges.dropFirst().firstIndex { abs($0 - x) <= 3 }.map { $0 - 1 }
    }

    override func resetCursorRects() {
        guard isEditable else { return }
        for edge in columnEdges.dropFirst() {
            addCursorRect(NSRect(x: edge - 3, y: 0, width: 6, height: bounds.height), cursor: .resizeLeftRight)
        }
    }

    /// The cell nearest a point in this view's coordinates.
    func cellID(at point: NSPoint) -> String? {
        let row = index(at: point.y, in: rowEdges)
        guard rows.indices.contains(row) else { return nil }
        let column = index(at: point.x, in: columnEdges)
        return rows[row].indices.contains(column) ? rows[row][column] : nil
    }

    // MARK: The text view

    /// Put the text view over a cell and give it the cell's text.
    func textView(forCell id: String) -> BlockTextView? {
        guard let cell = cells[id], let room = textFrame(ofCell: id) else { return nil }
        let view = editing ?? {
            let made = BlockTextView.make(editor: table?.editor)
            addSubview(made)
            editing = made
            return made
        }()
        if view.blockID != id || editingCell != id {
            // Whatever an input method was composing was for the cell before.
            view.inputContext?.discardMarkedText()
            let before = editingCell
            view.blockID = id
            editingCell = id
            write(cell.text, to: view, keepingSelection: false)
            // The cell left behind is drawn again, and this one no longer.
            for changed in [before, id].compactMap({ $0 }).compactMap(frame(ofCell:)) { setNeedsDisplay(changed) }
        }
        view.configure(isCode: false, editable: isEditable)
        view.isHidden = false
        if view.frame != room { view.frame = room }
        return view
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard !rows.isEmpty, !columnWidths.isEmpty else { return }
        let padding = EditorTheme.cellPadding
        let firstRow = index(at: dirtyRect.minY, in: rowEdges)
        let lastRow = index(at: dirtyRect.maxY, in: rowEdges)
        let firstColumn = index(at: dirtyRect.minX, in: columnEdges)
        let lastColumn = index(at: dirtyRect.maxX, in: columnEdges)

        for row in firstRow...lastRow where rows.indices.contains(row) {
            for column in firstColumn...lastColumn where rows[row].indices.contains(column) {
                let id = rows[row][column]
                guard let cell = cells[id] else { continue }
                let frame = NSRect(x: columnEdges[column], y: rowEdges[row], width: columnWidths[column], height: rowHeights[row])
                if cell.block.isHeader {
                    EditorTheme.headerColor.setFill()
                    frame.fill()
                }
                // The cell being typed in is drawn by its text view.
                if id == editingCell, editing?.isHidden == false { continue }
                layout.draw(cell.drawn, in: frame.insetBy(dx: padding.width, dy: padding.height))
            }
        }

        EditorTheme.ruleColor.setFill()
        let across = columnEdges[columnEdges.count - 1]
        let down = rowEdges[rowEdges.count - 1]
        for edge in rowEdges where edge >= dirtyRect.minY - 1 && edge <= dirtyRect.maxY + 1 {
            NSRect(x: 0, y: edge, width: across + 1, height: 1).fill(using: .sourceOver)
        }
        for edge in columnEdges where edge >= dirtyRect.minX - 1 && edge <= dirtyRect.maxX + 1 {
            NSRect(x: edge, y: 0, width: 1, height: down + 1).fill(using: .sourceOver)
        }
    }

    // MARK: Mouse

    /// A click in a cell puts the text view there and hands the click on,
    /// so that placing the caret and dragging out a selection are the text
    /// view's own.
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isEditable, let column = columnEdge(at: point.x), let table, let window {
            // On the edge of a column: drag it. The whole drag is one step
            // to undo.
            let start = columnWidths
            let origin = event.locationInWindow.x
            table.editor?.beginUndoGroup()
            while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                if next.type == .leftMouseUp { break }
                table.resizeColumn(column, by: next.locationInWindow.x - origin, from: start)
            }
            return
        }
        guard let view = cellID(at: point).flatMap(textView(forCell:)) else { return }
        window?.makeFirstResponder(view)
        view.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let view = cellID(at: convert(event.locationInWindow, from: nil)).flatMap(textView(forCell:)) else { return }
        window?.makeFirstResponder(view)
        view.rightMouseDown(with: event)
    }
}
