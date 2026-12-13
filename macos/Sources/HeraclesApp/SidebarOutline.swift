import AppKit
import HeraclesCore
import SwiftUI

extension NSPasteboard.PasteboardType {
    /// A note being dragged in the sidebar: its id. Nothing else in the app
    /// takes this, so a note picked up in the sidebar lands only there.
    static let sidebarNote = NSPasteboard.PasteboardType("com.heracles.notes.sidebar-note")
}

/// A row as the outline view holds it. The outline view tells its rows
/// apart by the object, so a row keeps one object for as long as it is
/// listed, whatever about its note changes.
final class SidebarItem: NSObject {
    var row: SidebarRow
    var children: [SidebarItem] = []

    init(_ row: SidebarRow) {
        self.row = row
    }
}

/// The sidebar's list of the library: an outline view, and the object that
/// answers its questions.
///
/// The list is the system's outline view and not a SwiftUI list because of
/// dragging. Where a drag may land between two rows of a tree, the line
/// that shows it, rows that open under a drag that waits, are the outline
/// view's own, and what it asks of the app a test can ask too.
@MainActor
final class SidebarOutlineController: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
    /// What may be done with a note dragged out of the sidebar, inside the app.
    static let dragOperations: NSDragOperation = [.move, .copy]

    let scrollView = NSScrollView()
    let outlineView: NSOutlineView

    /// Called when the person chooses a note's row.
    var choose: @MainActor (String) -> Void = { _ in }
    /// Asked to move a note: its id, the note it goes inside, and the
    /// neighbour it goes before.
    var move: @MainActor (_ id: String, _ parentID: String?, _ beforeID: String?) -> Void = { _, _, _ in }
    /// Import files let go on the sidebar: under a note, before one of the
    /// notes in it, or at its end.
    var importFiles: @MainActor (_ files: [URL], _ parentID: String?, _ beforeID: String?) -> Void = { _, _, _ in }
    /// The kinds of file the core reads, by extension.
    private let importable = Set(importExtensions())
    /// Asked what the menu of a note's row holds, and told which entry was taken.
    var menuEntries: @MainActor (Note) -> [SidebarMenuEntry] = { _ in [] }
    var perform: @MainActor (SidebarAction) -> Void = { _ in }

    private var library = Library()
    private var rows: [SidebarRow] = []
    private var roots: [SidebarItem] = []
    private var items: [String: SidebarItem] = [:]
    /// The notes' rows the person has opened, and the headings they have
    /// closed. A heading starts open and a note's row closed.
    private var opened: Set<String> = []
    private var closedHeadings: Set<String> = []
    private var hasShown = false
    /// The note whose row is to be the selected one, as last asked.
    private var selectedNote: String?
    /// True while the rows or the selection are being set from here. What
    /// the outline view reports then is not the person's doing.
    private var isShowing = false

    init(outlineView: NSOutlineView = NSOutlineView()) {
        self.outlineView = outlineView
        super.init()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("note"))
        column.resizingMask = .autoresizingMask
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        outlineView.style = .sourceList
        outlineView.rowSizeStyle = .default
        outlineView.floatsGroupRows = false
        outlineView.allowsMultipleSelection = false
        outlineView.allowsEmptySelection = true
        outlineView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        outlineView.backgroundColor = .clear
        outlineView.dataSource = self
        outlineView.delegate = self
        // A note is moved in the sidebar, and only within the app. A
        // whiteboard takes one as a link to it, which is a copy: the note
        // stays where it is. A file from outside is imported where it is
        // let go.
        outlineView.registerForDraggedTypes([.sidebarNote, .fileURL])
        outlineView.setDraggingSourceOperationMask(Self.dragOperations, forLocal: true)
        outlineView.setDraggingSourceOperationMask([], forLocal: false)
        // One menu, filled for the row under the click each time it is asked for.
        let menu = NSMenu()
        menu.delegate = self
        outlineView.menu = menu
        scrollView.documentView = outlineView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
    }

    // MARK: Showing the library

    /// Show this library, with the row of this note selected.
    func show(_ library: Library, selected: String?) {
        isShowing = true
        defer { isShowing = false }
        if !hasShown || library != self.library {
            hasShown = true
            self.library = library
            rows = SidebarRow.rows(for: library)
            rebuildItems()
            outlineView.reloadData()
            restoreOpenRows()
        }
        selectedNote = selected
        select(selected)
    }

    /// The items for the rows there are now. A row that was listed before
    /// keeps its object, so that it stays open and selected.
    private func rebuildItems() {
        var kept: [String: SidebarItem] = [:]
        func item(for row: SidebarRow) -> SidebarItem {
            let item = items[row.id] ?? SidebarItem(row)
            item.row = row
            item.children = row.children.map(item(for:))
            kept[row.id] = item
            return item
        }
        roots = rows.map(item(for:))
        items = kept
        opened.formIntersection(kept.keys)
        closedHeadings.formIntersection(kept.keys)
    }

    private func restoreOpenRows() {
        func restore(_ items: [SidebarItem]) {
            for item in items where !item.children.isEmpty {
                let isOpen = item.row.isHeading ? !closedHeadings.contains(item.row.id) : opened.contains(item.row.id)
                if isOpen {
                    outlineView.expandItem(item)
                    restore(item.children)
                } else {
                    outlineView.collapseItem(item)
                }
            }
        }
        restore(roots)
    }

    /// Open a row to show what is under it.
    func open(_ rowID: String) {
        guard let item = items[rowID] else { return }
        if item.row.isHeading { closedHeadings.remove(rowID) } else { opened.insert(rowID) }
        isShowing = true
        defer { isShowing = false }
        outlineView.expandItem(item)
    }

    func item(for rowID: String) -> SidebarItem? { items[rowID] }

    /// The rows showing, top to bottom, by their ids.
    var shownRowIDs: [String] {
        (0..<outlineView.numberOfRows).compactMap { (outlineView.item(atRow: $0) as? SidebarItem)?.row.id }
    }

    var selectedRowID: String? {
        (outlineView.item(atRow: outlineView.selectedRow) as? SidebarItem)?.row.id
    }

    /// Select the row of a note: the one in the tree when it is showing
    /// there, and otherwise the one in Favorites, Archive or Trash.
    private func select(_ noteID: String?) {
        guard let noteID else {
            outlineView.deselectAll(nil)
            return
        }
        // A click on a favorite stays on the favorite, though the same
        // note has a row in the tree.
        if let current = outlineView.item(atRow: outlineView.selectedRow) as? SidebarItem, current.row.note?.id == noteID {
            return
        }
        for place in [SidebarRow.Place.tree, .favorites, .archive, .trash] {
            guard let item = items["\(place.rawValue):\(noteID)"] else { continue }
            let row = outlineView.row(forItem: item)
            if row >= 0 {
                outlineView.selectRowIndexes([row], byExtendingSelection: false)
                outlineView.scrollRowToVisible(row)
                return
            }
        }
        outlineView.deselectAll(nil)
    }

    // MARK: What the outline view asks

    private func children(of item: Any?) -> [SidebarItem] {
        (item as? SidebarItem)?.children ?? roots
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        children(of: item).count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        children(of: item)[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        !children(of: item).isEmpty
    }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
        (item as? SidebarItem)?.row.isHeading ?? false
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        !((item as? SidebarItem)?.row.isHeading ?? true)
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let item = item as? SidebarItem else { return nil }
        // The outline view dresses a heading's row its own way. A row is
        // only ever used again for the kind it was made for.
        let identifier = item.row.isHeading ? SidebarCellView.heading : SidebarCellView.note
        let cell = outlineView.makeView(withIdentifier: identifier, owner: self) as? SidebarCellView ?? SidebarCellView(identifier)
        cell.show(item.row)
        return cell
    }

    // MARK: Dragging

    /// What a row puts on the pasteboard when it is picked up: its note's
    /// id. A heading that is not a note cannot be picked up, nor can what
    /// is in Archive or Trash, which is put back from its menu.
    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        guard let row = (item as? SidebarItem)?.row, let note = row.note, row.place == .tree || row.place == .favorites
        else { return nil }
        let written = NSPasteboardItem()
        written.setString(note.id, forType: .sidebarNote)
        return written
    }

    /// The note a drag carries and where it would land, let go at a place
    /// the outline view proposes. `nil` when it may not land there.
    private func landing(of info: any NSDraggingInfo, in item: Any?, at index: Int) -> (note: Note, landing: SidebarLanding)? {
        guard let id = info.draggingPasteboard.string(forType: .sidebarNote), let dragged = library.note(id) else { return nil }
        var place: Int? = index == NSOutlineViewDropOnItemIndex ? nil : index
        // Below the last row the outline view proposes its whole self.
        if item == nil, place == nil { place = roots.count }
        let target = (item as? SidebarItem)?.row
        guard let landing = SidebarDrop.landing(of: dragged, in: target, at: place, rows: rows, library: library) else { return nil }
        return (dragged, landing)
    }

    /// The files a drag carries that can be imported: those of a kind the
    /// core reads, and no folders. None when the drag is of a note.
    private func files(in info: any NSDraggingInfo) -> [URL] {
        let pasteboard = info.draggingPasteboard
        guard pasteboard.string(forType: .sidebarNote) == nil else { return [] }
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        return (urls ?? []).filter { url in
            // A folder may have a name that ends like a file's.
            let isFolder = url.hasDirectoryPath || (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            return !isFolder && importable.contains(url.pathExtension.lowercased())
        }
    }

    /// Where files let go at a place the outline view proposes would land.
    private func landing(ofFilesIn item: Any?, at index: Int) -> SidebarLanding? {
        let place: Int? = index == NSOutlineViewDropOnItemIndex ? nil : index
        return SidebarDrop.landing(ofNewNotesIn: (item as? SidebarItem)?.row, at: place, rows: rows, library: library)
    }

    func outlineView(
        _ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int
    ) -> NSDragOperation {
        if !files(in: info).isEmpty {
            guard let landing = landing(ofFilesIn: item, at: index) else { return [] }
            outlineView.setDropItem(landing.shownIn.flatMap { items[$0] }, dropChildIndex: landing.shownAt ?? NSOutlineViewDropOnItemIndex)
            return .copy
        }
        guard let landing = landing(of: info, in: item, at: index)?.landing else { return [] }
        // The line is drawn where the note will go, which is not always
        // where it is held: over a to-do list, it goes beside the list.
        outlineView.setDropItem(landing.shownIn.flatMap { items[$0] }, dropChildIndex: landing.shownAt ?? NSOutlineViewDropOnItemIndex)
        return .move
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        let dropped = files(in: info)
        if !dropped.isEmpty {
            guard let landing = landing(ofFilesIn: item, at: index) else { return false }
            // What they land in is opened, so that they are seen to arrive.
            if let into = landing.shownIn { open(into) }
            importFiles(dropped, landing.parentID, landing.beforeID)
            return true
        }
        guard let (dragged, landing) = landing(of: info, in: item, at: index) else { return false }
        // What it lands in is opened, so that it is seen to arrive.
        if let into = landing.shownIn.flatMap({ items[$0] }) {
            if into.row.isHeading { closedHeadings.remove(into.row.id) } else { opened.insert(into.row.id) }
        }
        move(dragged.id, landing.parentID, landing.beforeID)
        return true
    }

    // MARK: Menus

    /// The menu of a row, or `nil` for a heading that is not a note.
    func menu(for item: SidebarItem) -> NSMenu? {
        guard let note = item.row.note else { return nil }
        let menu = NSMenu()
        fill(menu, with: menuEntries(note))
        return menu
    }

    private func fill(_ menu: NSMenu, with entries: [SidebarMenuEntry]) {
        for entry in entries {
            if entry.isSeparator {
                menu.addItem(.separator())
            } else if !entry.children.isEmpty {
                let item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
                let submenu = NSMenu()
                fill(submenu, with: entry.children)
                item.submenu = submenu
                menu.addItem(item)
            } else {
                menu.addItem(ActionMenuItem(entry.title) { [weak self] in
                    if let action = entry.action { self?.perform(action) }
                })
            }
        }
    }

    /// A right-click: the menu is the one for the row under it.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let item = outlineView.item(atRow: outlineView.clickedRow) as? SidebarItem, let note = item.row.note else { return }
        fill(menu, with: menuEntries(note))
    }

    // MARK: Choosing, opening and closing

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !isShowing, let item = outlineView.item(atRow: outlineView.selectedRow) as? SidebarItem, let note = item.row.note
        else { return }
        choose(note.id)
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        guard !isShowing, let item = notification.userInfo?["NSObject"] as? SidebarItem else { return }
        if item.row.isHeading { closedHeadings.remove(item.row.id) } else { opened.insert(item.row.id) }
        reselect()
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard !isShowing, let item = notification.userInfo?["NSObject"] as? SidebarItem else { return }
        if item.row.isHeading { closedHeadings.insert(item.row.id) } else { opened.remove(item.row.id) }
        reselect()
    }

    /// A row that opens may bring the selected note's row into sight, and
    /// one that closes may take it away.
    private func reselect() {
        isShowing = true
        defer { isShowing = false }
        select(selectedNote)
    }
}

/// One row: the note's icon and its title, or a heading's title.
final class SidebarCellView: NSTableCellView {
    static let note = NSUserInterfaceItemIdentifier("sidebar-note")
    static let heading = NSUserInterfaceItemIdentifier("sidebar-heading")

    private let symbol = NSImageView()
    /// A note's own icon is an emoji, which is text.
    private let emoji = NSTextField(labelWithString: "")
    private let title = NSTextField(labelWithString: "")
    private var titleAfterIcon: NSLayoutConstraint!
    private var titleAtEdge: NSLayoutConstraint!

    init(_ identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        imageView = symbol
        textField = title
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        emoji.alignment = .center
        for view in [symbol, emoji, title] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        titleAfterIcon = title.leadingAnchor.constraint(equalTo: symbol.trailingAnchor, constant: 5)
        titleAtEdge = title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2)
        NSLayoutConstraint.activate([
            symbol.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            symbol.centerYAnchor.constraint(equalTo: centerYAnchor),
            symbol.widthAnchor.constraint(equalToConstant: 18),
            emoji.centerXAnchor.constraint(equalTo: symbol.centerXAnchor),
            emoji.centerYAnchor.constraint(equalTo: centerYAnchor),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            title.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -2),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ row: SidebarRow) {
        title.stringValue = row.title
        let icon = row.note?.icon ?? ""
        emoji.stringValue = icon
        emoji.isHidden = icon.isEmpty
        symbol.isHidden = row.note == nil || !icon.isEmpty
        symbol.image = row.note.flatMap { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil) }
        // A heading that is not a note has no icon to stand beside.
        titleAfterIcon.isActive = row.note != nil
        titleAtEdge.isActive = row.note == nil
    }
}

/// The sidebar's outline view, as SwiftUI places it.
struct SidebarOutline: NSViewRepresentable {
    let library: Library
    @Binding var selection: String?
    let menuEntries: @MainActor (Note) -> [SidebarMenuEntry]
    let perform: @MainActor (SidebarAction) -> Void
    let move: @MainActor (_ id: String, _ parentID: String?, _ beforeID: String?) -> Void
    var importFiles: @MainActor (_ files: [URL], _ parentID: String?, _ beforeID: String?) -> Void = { _, _, _ in }

    func makeCoordinator() -> SidebarOutlineController {
        SidebarOutlineController()
    }

    func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.scrollView
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        let controller = context.coordinator
        let selection = $selection
        controller.choose = { selection.wrappedValue = $0 }
        controller.menuEntries = menuEntries
        controller.perform = perform
        controller.move = move
        controller.importFiles = importFiles
        controller.show(library, selected: selection.wrappedValue)
    }
}
