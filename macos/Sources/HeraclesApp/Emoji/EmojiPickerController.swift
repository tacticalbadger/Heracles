import AppKit
import HeraclesCore
import SwiftUI

/// The panel an emoji is chosen from: for a note's icon, a callout's icon,
/// or the text. It holds every emoji this Mac can draw.
///
/// A field to look for one by a word, a menu of skin tones, a row of
/// buttons that jump to each group, the pictures under their headings, and
/// at the foot the name of the one pointed at. The keyboard starts in the
/// field: Return takes the first found, and ↓ goes into the pictures.
@MainActor
final class EmojiPickerController: NSViewController, NSCollectionViewDataSource, NSCollectionViewDelegate, NSSearchFieldDelegate {
    static let columns = 8
    /// How wide and how tall one picture's place is.
    static let side: CGFloat = 34
    static let margin: CGFloat = 8

    /// Eight pictures wide, and wider by the scroll bar where the system
    /// is set to draw one the whole time.
    static var size: NSSize {
        let bar = NSScroller.preferredScrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        return NSSize(width: CGFloat(columns) * side + margin * 2 + bar, height: 420)
    }

    private static let hands = ["✋", "✋🏻", "✋🏼", "✋🏽", "✋🏾", "✋🏿"]
    private static let toneNames = [
        "No skin tone", "Light skin tone", "Medium-light skin tone", "Medium skin tone", "Medium-dark skin tone", "Dark skin tone",
    ]

    let purpose: EmojiPurpose
    private let current: String?
    private let canRemove: Bool
    private let catalog: EmojiCatalog
    private let memory: EmojiMemory
    /// What was chosen lately, as it was when the panel opened.
    private let recent: [String]
    private let done: (String?) -> Void

    /// The headings and pictures on show.
    private(set) var sections: [EmojiSection] = []
    /// The section whose heading was last at or above the top of what is
    /// in sight: the one its button is lit for.
    private(set) var activeSection = 0 {
        didSet { lightButtons() }
    }
    private(set) var groupButtons: [NSButton] = []

    let searchField = NSSearchField()
    let tonePopUp = NSPopUpButton()
    let grid = EmojiGridView()
    let nameLabel = NSTextField(labelWithString: "")
    let removeButton = NSButton(title: "Remove", target: nil, action: nil)
    private let bar = NSStackView()
    private let scrollView = NSScrollView()

    /// `choose` is handed the emoji, or `nil` for Remove.
    init(
        purpose: EmojiPurpose, current: String? = nil, canRemove: Bool = false, catalog: EmojiCatalog = .system,
        memory: EmojiMemory = .standard, choose: @escaping (String?) -> Void
    ) {
        self.purpose = purpose
        self.current = current
        self.canRemove = canRemove
        self.catalog = catalog
        self.memory = memory
        recent = memory.recent
        done = choose
        super.init(nibName: nil, bundle: nil)
        preferredContentSize = Self.size
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: The views

    override func loadView() {
        let size = Self.size
        let root = NSView(frame: NSRect(origin: .zero, size: size))

        searchField.placeholderString = "Search emoji"
        searchField.delegate = self
        searchField.sendsSearchStringImmediately = true
        searchField.setAccessibilityLabel("Search emoji")

        for (index, hand) in Self.hands.enumerated() {
            tonePopUp.addItem(withTitle: hand)
            tonePopUp.item(at: index)?.toolTip = Self.toneNames[index]
        }
        tonePopUp.selectItem(at: memory.tone)
        tonePopUp.target = self
        tonePopUp.action = #selector(toneChosen)
        tonePopUp.toolTip = "Skin tone"
        tonePopUp.setAccessibilityLabel("Skin tone")

        bar.orientation = .horizontal
        bar.distribution = .fillEqually
        bar.spacing = 0

        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: Self.side, height: Self.side)
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 0
        layout.sectionInset = NSEdgeInsets(top: 0, left: Self.margin, bottom: 6, right: Self.margin)
        layout.headerReferenceSize = NSSize(width: 0, height: EmojiHeaderView.height)
        grid.collectionViewLayout = layout
        grid.dataSource = self
        grid.delegate = self
        grid.isSelectable = true
        grid.allowsEmptySelection = true
        grid.allowsMultipleSelection = false
        grid.backgroundColors = [.clear]
        grid.register(EmojiCell.self, forItemWithIdentifier: EmojiCell.identifier)
        grid.register(
            EmojiHeaderView.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
            withIdentifier: EmojiHeaderView.identifier)
        grid.choose = { [weak self] path in
            guard let self, let tile = self.tile(at: path) else { return }
            self.choose(tile.text)
        }
        grid.pointerMoved = { [weak self] in self?.refreshName() }
        grid.variants = { [weak self] path in self?.variantsMenu(at: path) }
        grid.leaveUpward = { [weak self] in
            guard let self else { return }
            self.grid.deselectAll(nil)
            self.view.window?.makeFirstResponder(self.searchField)
            self.refreshName()
        }

        scrollView.documentView = grid
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)

        nameLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        nameLabel.textColor = .secondaryLabelColor
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        removeButton.controlSize = .small
        removeButton.bezelStyle = .rounded
        removeButton.target = self
        removeButton.action = #selector(remove)
        removeButton.isHidden = !canRemove

        for view in [searchField, tonePopUp, bar, scrollView, nameLabel, removeButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: size.width),
            root.heightAnchor.constraint(equalToConstant: size.height),
            searchField.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            searchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.margin),
            tonePopUp.leadingAnchor.constraint(equalTo: searchField.trailingAnchor, constant: 6),
            tonePopUp.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Self.margin),
            tonePopUp.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            tonePopUp.widthAnchor.constraint(equalToConstant: 58),
            bar.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 8),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.margin),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Self.margin),
            bar.heightAnchor.constraint(equalToConstant: 22),
            scrollView.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -30),
            nameLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.margin + 2),
            nameLabel.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -15),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: removeButton.leadingAnchor, constant: -8),
            removeButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Self.margin),
            removeButton.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
        ])
        view = root
        reload()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(searchField)
    }

    /// True while something is typed in the field.
    private var isSearching: Bool {
        !searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Work out what to show from the field and the tone, and show it.
    private func reload() {
        sections = isSearching
            ? [catalog.found(searchField.stringValue, tone: memory.tone)]
            : catalog.sections(for: purpose, recent: recent, tone: memory.tone)
        grid.forgetPointer()
        grid.reloadData()
        // The buttons are for the groups. While something is looked for
        // they stay as they are, switched off.
        if isSearching {
            for button in groupButtons { button.isEnabled = false }
            lightButtons()
        } else {
            buildBar()
        }
        // What is found is taken with Return, so the first is marked.
        if isSearching, let first = firstPath {
            grid.selectItems(at: [first], scrollPosition: [])
        }
        refreshName()
    }

    private func buildBar() {
        for button in groupButtons { button.removeFromSuperview() }
        groupButtons = sections.enumerated().map { index, section in
            let image = NSImage(systemSymbolName: section.symbol, accessibilityDescription: section.title)
            let button = image.map { NSButton(image: $0, target: self, action: #selector(jump(_:))) }
                ?? NSButton(title: String(section.title.prefix(1)), target: self, action: #selector(jump(_:)))
            button.isBordered = false
            button.tag = index
            button.toolTip = section.title
            button.setAccessibilityLabel(section.title)
            return button
        }
        for button in groupButtons { bar.addArrangedSubview(button) }
        lightButtons()
    }

    private func lightButtons() {
        for button in groupButtons {
            button.contentTintColor = button.tag == activeSection && !isSearching ? .controlAccentColor : .secondaryLabelColor
        }
    }

    // MARK: The pictures

    func numberOfSections(in collectionView: NSCollectionView) -> Int { sections.count }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].tiles.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: EmojiCell.identifier, for: indexPath)
        if let cell = item.view as? EmojiCellView, let tile = tile(at: indexPath) {
            cell.tile = tile
            cell.isCurrent = isCurrent(tile)
            cell.isUnderPointer = grid.pointed == indexPath
            cell.press = { [weak self] in self?.choose(tile.text) }
        }
        return item
    }

    func collectionView(
        _ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
        at indexPath: IndexPath
    ) -> NSView {
        let view = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: EmojiHeaderView.identifier, for: indexPath)
        (view as? EmojiHeaderView)?.title = sections.indices.contains(indexPath.section) ? sections[indexPath.section].title : ""
        return view
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        refreshName()
    }

    private func tile(at path: IndexPath) -> EmojiTile? {
        guard sections.indices.contains(path.section), sections[path.section].tiles.indices.contains(path.item) else { return nil }
        return sections[path.section].tiles[path.item]
    }

    /// The first picture there is.
    private var firstPath: IndexPath? {
        sections.firstIndex { !$0.tiles.isEmpty }.map { IndexPath(item: 0, section: $0) }
    }

    /// True for the icon there is now, in whatever skin tone it or the
    /// picture is.
    func isCurrent(_ tile: EmojiTile) -> Bool {
        guard let current, !current.isEmpty else { return false }
        return (catalog.choice(for: tile.text)?.text ?? tile.text) == (catalog.choice(for: current)?.text ?? current)
    }

    /// The name of the picture pointed at, or of the one the keyboard is
    /// on, or what the panel is for.
    private func refreshName() {
        let tile = (grid.pointed ?? grid.selectionIndexPaths.first).flatMap(tile(at:))
        nameLabel.stringValue = tile.map { $0.name.isEmpty ? $0.text : $0.name } ?? purpose.prompt
    }

    /// Every tone of a picture, for the menu a right-click on it brings up.
    private func variantsMenu(at path: IndexPath) -> NSMenu? {
        guard let tile = tile(at: path), !tile.variants.isEmpty else { return nil }
        let menu = NSMenu()
        for variant in tile.variants {
            menu.addItem(ActionMenuItem(variant) { [weak self] in self?.choose(variant) })
        }
        return menu
    }

    // MARK: Choosing

    /// Take an emoji: it is remembered, and handed over.
    func choose(_ emoji: String) {
        memory.note(emoji)
        done(emoji)
    }

    @objc private func remove() { done(nil) }

    @objc private func toneChosen() {
        memory.tone = tonePopUp.indexOfSelectedItem
        reload()
    }

    @objc private func jump(_ sender: NSButton) { show(section: sender.tag) }

    /// Bring a section's heading to the top of what is in sight, or as
    /// near as the end of the pictures allows.
    func show(section: Int) {
        grid.layoutSubtreeIfNeeded()
        guard !isSearching, let heading = heading(of: section) else { return }
        let furthest = max(grid.frame.height - scrollView.contentSize.height, 0)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(heading.minY, furthest)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        activeSection = section
    }

    private func heading(of section: Int) -> NSRect? {
        grid.layoutAttributesForSupplementaryElement(
            ofKind: NSCollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: section))?.frame
    }

    @objc private func scrolled() {
        // The pointer has not moved, and what is under it has.
        grid.findPointer()
        guard !isSearching else { return }
        let top = grid.visibleRect.minY
        var active = 0
        for section in sections.indices {
            if let heading = heading(of: section), heading.minY <= top + 1 { active = section }
        }
        if active != activeSection { activeSection = active }
    }

    // MARK: The field

    func controlTextDidChange(_ notification: Notification) {
        reload()
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            // The first found, or the one the arrow keys were left on.
            if isSearching, let tile = (grid.selectionIndexPaths.first ?? firstPath).flatMap(tile(at:)) {
                choose(tile.text)
            }
            return true
        case #selector(NSResponder.moveDown(_:)):
            guard let first = firstPath else { return true }
            view.window?.makeFirstResponder(grid)
            if grid.selectionIndexPaths.isEmpty { grid.selectItems(at: [first], scrollPosition: .nearestHorizontalEdge) }
            refreshName()
            return true
        default:
            return false
        }
    }
}

/// The pictures: a collection view of the system's, so that only those in
/// sight are made. A click chooses, where the system's would only select.
final class EmojiGridView: NSCollectionView {
    var choose: (IndexPath) -> Void = { _ in }
    var pointerMoved: () -> Void = {}
    var variants: (IndexPath) -> NSMenu? = { _ in nil }
    /// ↑ was pressed in the first row.
    var leaveUpward: () -> Void = {}

    /// The picture the pointer is over.
    private(set) var pointed: IndexPath?
    private var pressed: IndexPath?
    private var tracking: NSTrackingArea?

    func frame(of path: IndexPath) -> NSRect {
        layoutAttributesForItem(at: path)?.frame ?? .zero
    }

    /// The picture at a point of the grid. Asked of the layout, which
    /// knows where every picture is, made or not.
    func path(at point: NSPoint) -> IndexPath? {
        let spot = NSRect(x: point.x, y: point.y, width: 1, height: 1)
        return collectionViewLayout?.layoutAttributesForElements(in: spot)
            .first { $0.representedElementCategory == .item && $0.frame.contains(point) }?.indexPath
    }

    private func path(at event: NSEvent) -> IndexPath? {
        path(at: convert(event.locationInWindow, from: nil))
    }

    // A click is a button's: down and up on the same picture.
    override func mouseDown(with event: NSEvent) {
        pressed = path(at: event)
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        if let path = path(at: event), path == pressed { choose(path) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        path(at: event).flatMap(variants)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76, 49:  // Return, Enter, Space
            if let path = selectionIndexPaths.first { choose(path) }
        case 126:  // ↑
            if let path = selectionIndexPaths.first, path.section == 0, path.item < EmojiPickerController.columns {
                leaveUpward()
            } else {
                super.keyDown(with: event)
            }
        default:
            super.keyDown(with: event)
        }
    }

    // MARK: The pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) { point(at: path(at: event)) }
    override func mouseEntered(with event: NSEvent) { point(at: path(at: event)) }
    override func mouseExited(with event: NSEvent) { point(at: nil) }

    /// Look again at what is under the pointer, after the pictures moved
    /// under it.
    func findPointer() {
        guard let window, pointed != nil || tracking != nil else { return }
        let place = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        point(at: visibleRect.contains(place) ? path(at: place) : nil)
    }

    /// The pictures are about to be others.
    func forgetPointer() { pointed = nil }

    private func point(at path: IndexPath?) {
        guard path != pointed else { return }
        for (old, lit) in [(pointed, false), (path, true)] {
            if let old, let cell = item(at: old)?.view as? EmojiCellView { cell.isUnderPointer = lit }
        }
        pointed = path
        pointerMoved()
    }
}

/// One picture's place in the grid.
final class EmojiCell: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("emoji")

    override func loadView() {
        view = EmojiCellView(frame: NSRect(x: 0, y: 0, width: EmojiPickerController.side, height: EmojiPickerController.side))
    }

    override var isSelected: Bool {
        didSet { (view as? EmojiCellView)?.isChosen = isSelected }
    }
}

/// An emoji drawn in its place, lit when the pointer or the keyboard is on
/// it, and marked when it is the icon there is now. To VoiceOver it is a
/// button that says its name.
final class EmojiCellView: NSView {
    private static let font = NSFont.systemFont(ofSize: 22)

    var tile = EmojiTile(text: "", name: "", variants: []) {
        didSet {
            picture = NSAttributedString(string: tile.text, attributes: [.font: Self.font])
            toolTip = tile.name.isEmpty ? nil : tile.name
            needsDisplay = true
        }
    }
    var press: () -> Void = {}
    var isChosen = false { didSet { if isChosen != oldValue { needsDisplay = true } } }
    var isUnderPointer = false { didSet { if isUnderPointer != oldValue { needsDisplay = true } } }
    var isCurrent = false { didSet { if isCurrent != oldValue { needsDisplay = true } } }
    private var picture = NSAttributedString()

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
        if isChosen || isUnderPointer {
            NSColor.controlAccentColor.withAlphaComponent(isChosen ? 0.3 : 0.18).setFill()
            shape.fill()
        }
        if isCurrent {
            NSColor.controlAccentColor.setStroke()
            shape.lineWidth = 1.5
            shape.stroke()
        }
        let size = picture.size()
        picture.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { tile.name.isEmpty ? tile.text : tile.name }

    override func accessibilityPerformPress() -> Bool {
        press()
        return true
    }
}

/// A heading over a group of pictures.
final class EmojiHeaderView: NSView, NSCollectionViewElement {
    static let identifier = NSUserInterfaceItemIdentifier("emoji-heading")
    static let height: CGFloat = 24

    var title = "" {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium), .foregroundColor: NSColor.secondaryLabelColor,
        ]
        NSAttributedString(string: title, attributes: attributes).draw(at: NSPoint(x: EmojiPickerController.margin + 2, y: 5))
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { title }
}

/// The panel, for a SwiftUI popover.
struct EmojiPanel: NSViewControllerRepresentable {
    let purpose: EmojiPurpose
    let current: String?
    let canRemove: Bool
    let choose: (String?) -> Void

    func makeNSViewController(context: Context) -> EmojiPickerController {
        EmojiPickerController(purpose: purpose, current: current, canRemove: canRemove, choose: choose)
    }

    func updateNSViewController(_ controller: EmojiPickerController, context: Context) {}
}
