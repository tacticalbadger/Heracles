import AppKit

/// One row of the menu opened with `/` in a map: what it shows, the other
/// words that find it, and the command it gives.
struct MapMenuItem: Equatable, Sendable {
    var title: String
    var detail: String
    var symbol: String
    /// Other words people look for this by. Each is one lowercase word: a
    /// space typed after the slash closes the menu.
    var otherNames: [String]
    var command: MapCommand

    /// The item's row in the menu.
    var row: SlashMenuItem { SlashMenuItem(title: title, detail: detail, symbol: symbol) }

    /// Everything a topic can carry, and what lies between topics, in the
    /// order the menu lists them.
    static let all: [MapMenuItem] = {
        let carried = [
            MapMenuItem(title: "Checkbox", detail: "A box to tick", symbol: "checkmark.square", otherNames: ["todo", "task", "tick"],
                        command: .checkbox),
            MapMenuItem(title: "Marker…", detail: "An emoji on the topic", symbol: "face.smiling",
                        otherNames: ["emoji", "icon", "priority", "flag", "star"], command: .marker),
            MapMenuItem(title: "Label…", detail: "Words to sort by", symbol: "tag", otherNames: ["tag"], command: .label),
            MapMenuItem(title: "Link…", detail: "An address or a note", symbol: "link", otherNames: ["url", "web", "note"],
                        command: .link),
            MapMenuItem(title: "Picture…", detail: "A picture file", symbol: "photo", otherNames: ["image", "photo"], command: .picture),
            MapMenuItem(title: "Note", detail: "Words under the topic", symbol: "note.text", otherNames: ["text", "details"],
                        command: .note),
            MapMenuItem(title: "Relationship", detail: "An arrow to a topic",
                        symbol: "point.topleft.down.to.point.bottomright.curvepath", otherNames: ["arrow", "connect", "link"],
                        command: .relationship),
            MapMenuItem(title: "Boundary", detail: "A frame round siblings", symbol: "rectangle.dashed", otherNames: ["frame", "group"],
                        command: .boundary),
            MapMenuItem(title: "Summary", detail: "A bracket and a topic", symbol: "curlybraces", otherNames: ["bracket", "brace"],
                        command: .summary),
        ]
        let colours = BoardColor.allCases.map { color in
            MapMenuItem(title: color.title, detail: "Colour", symbol: "circle.fill", otherNames: ["colour", "color"],
                        command: .color(color))
        } + [
            MapMenuItem(title: "No Colour", detail: "The parent's colour", symbol: "circle.slash", otherNames: ["colour", "color"],
                        command: .color(nil))
        ]
        let symbols: [MapStructure: String] = [
            .map: "point.3.connected.trianglepath.dotted", .right: "arrow.right", .left: "arrow.left", .org: "rectangle.3.group",
            .tree: "list.bullet.indent", .timeline: "calendar.day.timeline.left", .fishbone: "fish",
        ]
        let shapes = MapStructure.menuOrder.map { shape in
            MapMenuItem(title: shape.title, detail: "Shape", symbol: symbols[shape] ?? "rectangle.3.group",
                        otherNames: ["shape", "layout", "structure"], command: .shape(shape))
        } + [
            MapMenuItem(title: "Same as the Map", detail: "The map's shape", symbol: "arrow.uturn.backward",
                        otherNames: ["shape", "layout", "structure"], command: .shape(nil))
        ]
        return carried + colours + shapes
    }()

    /// The items that match what was typed after the slash, in the order
    /// the editor's slash menu has: those whose title begins with it, then
    /// those whose title holds it, then those another of their names
    /// begins with.
    static func matching(_ query: String, among items: [MapMenuItem]) -> [MapMenuItem] {
        let query = query.lowercased()
        guard !query.isEmpty else { return items }
        let starts = items.filter { $0.title.lowercased().hasPrefix(query) }
        let contains = items.filter { !$0.title.lowercased().hasPrefix(query) && $0.title.lowercased().contains(query) }
        let byOtherName = items.filter { item in
            !item.title.lowercased().contains(query) && item.otherNames.contains { $0.hasPrefix(query) }
        }
        return starts + contains + byOtherName
    }
}

/// The menu opened with `/`, while it is open.
struct MapMenuState {
    /// Where the slash is in the title with the caret. `nil` for the menu
    /// opened with no caret, whose query is typed nowhere but here.
    var slash: Int?
    var query = ""
    var matches: [MapMenuItem] = []
}

// The menu opened with `/`, and what it gives.
//
// There are no panels to go looking for: everything a topic can carry is in
// one menu at the topic, opened with `/` in a title or with topics
// selected. The same list is the right-click menu. The menu is the editor's
// own view, shown in the layer over the canvas that is not magnified, with
// rules of its own for where it opens: it lists what a topic carries, not
// kinds of block.
extension MindMapController {
    static let menuEmptyText = "Nothing by that name"
    /// A run after the slash longer than this is not looking for an item.
    static let longestMenuQuery = 24

    func setUpMenuAndPanels() {
        menuView.emptyText = Self.menuEmptyText
        menuView.isHidden = true
        menuView.choose = { [weak self] index in self?.chooseMenuItem(at: index) }
        floatingView.addSubview(menuView)
        showPanel = { [weak self] controller, anchor, view in
            guard let self else { return }
            // One panel at a time. The one going is let go of first, so
            // that its closing is not taken for this one's.
            let previous = popover
            popover = nil
            previous?.close()
            let popover = NSPopover()
            popover.behavior = .transient
            popover.delegate = self
            popover.contentViewController = controller
            self.popover = popover
            popover.show(relativeTo: anchor, of: view, preferredEdge: .maxY)
        }
        choosePictureFile = { [weak self] done in self?.runPictureOpenPanel(done) }
    }

    // MARK: Opening and narrowing

    /// What the open menu lists. `nil` with none open.
    var menuItems: [MapMenuItem]? { menu?.matches }

    /// What can be chosen now.
    private var offeredItems: [MapMenuItem] {
        MapMenuItem.all.filter { canPerform($0.command) }
    }

    /// Open the menu for what is selected, with no caret, under the first
    /// topic selected.
    func openMenu() {
        guard typing == nil, isEditable, !selection.isEmpty else { return }
        menu = MapMenuState(slash: nil)
        menuView.selected = 0
        refreshMenu()
    }

    /// A slash was just typed in a title: open the menu where the editor
    /// would, at the start or after a space or a line break, so that a
    /// slash in a date or a path is only a slash. Only in a topic's title:
    /// what the menu gives is a topic's.
    func openMenuInTitle() {
        guard let id = typing, document.topics[id] != nil, isEditable else { return }
        let text = textView.string as NSString
        let caret = textView.selectedRange()
        let start = caret.location - 1
        guard caret.length == 0, start >= 0, start < text.length, text.character(at: start) == 47 else { return }
        if start > 0 {
            guard let before = Unicode.Scalar(text.character(at: start - 1)), CharacterSet.whitespacesAndNewlines.contains(before)
            else { return }
        }
        menu = MapMenuState(slash: start)
        menuView.selected = 0
    }

    /// The title changed or its caret moved: narrow the menu by what is
    /// between the slash and the caret, or close it when the caret has
    /// left that run, the run holds a space, or it is too long to be a name.
    func updateMenuInTitle() {
        guard let start = menu?.slash else { return }
        let text = textView.string as NSString
        let caret = textView.selectedRange()
        guard typing != nil, caret.length == 0, caret.location > start, start < text.length, text.character(at: start) == 47
        else {
            closeMenu()
            return
        }
        let query = text.substring(with: NSRange(location: start + 1, length: caret.location - start - 1))
        guard !query.contains(where: { $0.isWhitespace || $0.isNewline }), query.count <= Self.longestMenuQuery else {
            closeMenu()
            return
        }
        menu?.query = query
        refreshMenu()
    }

    func closeMenu() {
        menu = nil
        menuView.isHidden = true
    }

    /// List what matches the query, and show the menu where it belongs.
    private func refreshMenu() {
        guard let query = menu?.query else { return }
        let matches = MapMenuItem.matching(query, among: offeredItems)
        menu?.matches = matches
        menuView.items = matches.map(\.row)
        menuView.selected = min(menuView.selected, max(matches.count - 1, 0))
        menuView.isHidden = false
        placeMenu()
    }

    /// Under the topic, or above it when there is no room below, inside the
    /// pane: the topic with the caret, or the first selected.
    func placeMenu() {
        guard menu != nil else { return }
        let target = typing ?? selectionInOrder.first { layout.frames[$0] != nil } ?? selectionInOrder.first
        let rect = target.flatMap { layout.frames[$0] ?? titleRect(of: $0) } ?? CGRect(x: visibleMap.midX, y: visibleMap.midY, width: 0, height: 0)
        let anchor = canvas.convert(rect, to: floatingView)
        let size = menuView.fittingSize
        let room = floatingView.bounds
        let x = min(max(anchor.minX, room.minX + 8), max(room.maxX - size.width - 8, room.minX))
        var y = anchor.maxY + 6
        if y + size.height > room.maxY, anchor.minY - size.height - 6 >= room.minY { y = anchor.minY - size.height - 6 }
        y = min(max(y, room.minY), max(room.maxY - size.height, room.minY))
        // In front of anything else shown over the canvas.
        if floatingView.subviews.last !== menuView { floatingView.addSubview(menuView, positioned: .above, relativeTo: nil) }
        menuView.frame = NSRect(origin: NSPoint(x: x, y: y), size: size)
    }

    /// The map was scrolled: the menu goes with its topic, and closes when
    /// the topic has gone out of sight.
    func menuFollowsScroll() {
        guard menu != nil else { return }
        let target = typing ?? selectionInOrder.first { layout.frames[$0] != nil } ?? selectionInOrder.first
        if let rect = target.flatMap({ layout.frames[$0] ?? titleRect(of: $0) }), !rect.intersects(visibleMap) {
            closeMenu()
            return
        }
        placeMenu()
    }

    /// The canvas gave the keyboard to something else: the menu opened
    /// there with no caret goes, as it would at a click.
    func canvasLostKeyboard() {
        if menu != nil, menu?.slash == nil { closeMenu() }
    }

    private func moveMenuSelection(by step: Int) {
        let count = menuView.items.count
        guard count > 0 else { return }
        menuView.selected = (menuView.selected + step + count) % count
    }

    // MARK: Keys while it is open

    /// A command of the title's text view while the menu is open: the
    /// arrows move, Return and Tab choose, Escape closes. With nothing
    /// matching, Return and Tab close the menu and are the title's again.
    /// False for what the menu leaves to the title.
    func handleMenuCommand(_ selector: Selector) -> Bool {
        // Only the menu opened in this title; with an input method
        // composing, Return only confirms it.
        guard menu?.slash != nil, !textView.hasMarkedText() else { return false }
        switch selector {
        case #selector(NSResponder.moveDown(_:)):
            moveMenuSelection(by: 1)
        case #selector(NSResponder.moveUp(_:)):
            moveMenuSelection(by: -1)
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
            guard menu?.matches.isEmpty == false else {
                closeMenu()
                return false
            }
            chooseMenuItem(at: menuView.selected)
        case #selector(NSResponder.cancelOperation(_:)):
            closeMenu()
        default:
            return false
        }
        return true
    }

    /// A key with no caret while the menu is open. Letters narrow it,
    /// Delete shortens what was typed and closes the menu when nothing is
    /// left; the arrows move, Return and Tab choose, Escape closes. With
    /// nothing matching, Return and Tab only close it: a sibling or a child
    /// made then would be a surprise. Any other key closes it and goes on
    /// to mean what it means with no menu.
    func handleMenuKey(_ event: NSEvent) -> Bool {
        guard let state = menu, state.slash == nil else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch (event.keyCode, modifiers) {
        case (125, []):  // Down
            moveMenuSelection(by: 1)
            return true
        case (126, []):  // Up
            moveMenuSelection(by: -1)
            return true
        case (36, []), (76, []), (48, []):  // Return, Enter, Tab
            if state.matches.isEmpty {
                closeMenu()
            } else {
                chooseMenuItem(at: menuView.selected)
            }
            return true
        case (53, []), (117, []):  // Escape; Forward Delete, which must not delete what the menu is for
            closeMenu()
            return true
        case (51, []):  // Delete
            guard !state.query.isEmpty else {
                closeMenu()
                return true
            }
            menu?.query.removeLast()
            refreshMenu()
            return true
        default:
            break
        }
        if modifiers.isDisjoint(with: [.command, .control]), let characters = event.characters,
            let first = characters.unicodeScalars.first, Self.isTyped(first)
        {
            let query = state.query + characters
            // A space ends a run after a slash, as in a title.
            guard !characters.contains(where: \.isWhitespace), query.count <= Self.longestMenuQuery else {
                closeMenu()
                return true
            }
            menu?.query = query
            refreshMenu()
            return true
        }
        closeMenu()
        return false
    }

    // MARK: Choosing

    /// Take an item: the slash and what followed it go out of the title,
    /// and the command is done. A checkbox, a colour and a shape leave the
    /// caret where it was. Everything else ends the typing, by `perform`'s
    /// rule: a topic just made with nothing in it goes, except that one
    /// waits for the panel of Marker…, Label…, Link… or Picture….
    func chooseMenuItem(at index: Int) {
        guard let state = menu, state.matches.indices.contains(index) else { return }
        let item = state.matches[index]
        closeMenu()
        if let start = state.slash, typing != nil { removeTypedRun(from: start) }
        perform(item.command)
    }

    /// Take the run from the slash to the caret out of the title, as a
    /// step of the title's own history, and put the title in the map as
    /// every keystroke does, with no step of the map's. A run at the end of
    /// the title takes the space before its slash too, which was typed only
    /// to open the menu.
    private func removeTypedRun(from slash: Int) {
        guard let storage = textView.textStorage, slash < storage.length else { return }
        let end = min(max(textView.selectedRange().location, slash + 1), storage.length)
        let text = storage.string as NSString
        let start = end == storage.length && slash > 0 && text.character(at: slash - 1) == 32 ? slash - 1 : slash
        let without = NSMutableAttributedString(attributedString: storage)
        without.deleteCharacters(in: NSRange(location: start, length: end - start))
        textView.replaceAll(with: without, selecting: NSRange(location: start, length: 0))
    }

    // MARK: The commands

    /// The topics selected, in the order they were selected.
    var selectedTopicsInOrder: [String] {
        selectionInOrder.filter { document.topics[$0] != nil }
    }

    /// Relationship, Boundary, Summary, Checkbox, Marker…, Label…, Link…
    /// and Picture…, once `perform` has found they can be done. Every
    /// change is one step, and its ids are made before it, never inside.
    func performCarried(_ command: MapCommand) {
        let topics = selectedTopicsInOrder
        switch command {
        case .checkbox:
            let everyOneHasOne = topics.allSatisfy { document.topics[$0]?.check != nil }
            change { $0.update(Set(topics)) { $0.check = everyOneHasOne ? nil : ($0.check ?? .todo) } }
        case .marker:
            guard let first = topics.first, let frame = layout.frames[first] else { return }
            showMarkerPicker(adding: Set(topics), beside: frame)
        case .label:
            showLabelField()
        case .link:
            showLinkField()
        case .picture:
            choosePicture()
        case .relationship:
            guard selection.count == 2, topics.count == 2 else {
                // One or none: the pointer draws it, from a topic to another.
                isDrawingRelationship = true
                return
            }
            let id = newID()
            var made: String?
            change { made = $0.addRelation(from: topics[0], to: topics[1]) { id } }
            if let made, document.relations.contains(where: { $0.id == made }) { select([made]) }
        case .boundary:
            let id = newID()
            change { $0.addBoundary(around: Set(topics)) { id } }
        case .summary:
            // Its topic and the first title typed into it are one step, as
            // a topic made by a key is, and taken away if left empty.
            let id = newID()
            addTopic { $0.addSummary(of: Set(topics)) { id } }
        default:
            break
        }
    }

    // MARK: The right-click menu

    /// The menu for a right-click at a point of the map. On a topic, a
    /// boundary or a relationship, the same list as the slash menu's, after
    /// what makes topics and before what folds and deletes them; a topic
    /// not selected is selected alone first. On empty canvas, what can be
    /// put there. Its items act through `perform`, as every command does.
    func context(at point: CGPoint) -> NSMenu? {
        // A right-click ends the typing, which can change the map: every
        // other view hands over what it holds first, as for a command.
        othersHandOver()
        closeMenu()
        // A right-click is a click elsewhere, which closes an open note.
        closeNote()
        endTyping()
        let line = onMap(Self.lineReach)
        let hit = layout.topic(at: point) ?? document.relation(at: point, in: layout, within: line, words: relationWordsSize)
            ?? layout.boundary(at: point, within: line)
        guard let hit else { return canvasMenu(at: point) }
        if !selection.contains(hit) { select([hit]) }
        return topicMenu()
    }

    private func topicMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (title, command) in [("Add Child", MapCommand.addChild), ("Add Sibling", .addSibling), ("Add Parent", .addParent),
                                 ("Edit Title", .editTitle)]
        {
            menu.addItem(commandItem(title, command))
        }
        menu.addItem(.separator())
        for item in MapMenuItem.all {
            switch item.command {
            case .color, .shape: continue
            default: menu.addItem(commandItem(item.title, item.command))
            }
        }
        let colours = NSMenu()
        colours.autoenablesItems = false
        for item in MapMenuItem.all {
            if case .color = item.command { colours.addItem(commandItem(item.title, item.command)) }
        }
        menu.addItem(submenu("Colour", colours, enabled: canPerform(.color(nil))))
        let shapes = NSMenu()
        shapes.autoenablesItems = false
        for item in MapMenuItem.all {
            guard case .shape(let shape) = item.command else { continue }
            let entry = commandItem(item.title, item.command)
            entry.state = canPerform(item.command) && currentShape == shape ? .on : .off
            shapes.addItem(entry)
        }
        menu.addItem(submenu("Shape", shapes, enabled: canPerform(.shape(.map))))
        menu.addItem(.separator())
        menu.addItem(commandItem("Fold", .fold))
        menu.addItem(commandItem("Delete Topic Only", .deleteTopicOnly))
        menu.addItem(commandItem("Delete", .delete))
        return menu
    }

    private func canvasMenu(at point: CGPoint) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(actionItem("Add Floating Topic Here", enabled: isEditable && letsTopicsFloat) { [weak self] in
            guard let self else { return }
            // As a command does: any other view of the map hands over first.
            othersHandOver()
            addFloatingTopic(at: point)
        })
        // What is pasted floats at the click, not in the middle of the view.
        menu.addItem(actionItem("Paste", enabled: canPerform(.paste)) { [weak self] in self?.paste(at: point) })
        menu.addItem(.separator())
        let looks = NSMenu()
        looks.autoenablesItems = false
        for look in MapLookName.allCases {
            let entry = commandItem(look.title, .look(look))
            entry.state = document.look == look ? .on : .off
            looks.addItem(entry)
        }
        menu.addItem(submenu("Look", looks, enabled: canPerform(.look(.classic))))
        return menu
    }

    private func commandItem(_ title: String, _ command: MapCommand) -> NSMenuItem {
        actionItem(title, enabled: canPerform(command)) { [weak self] in self?.perform(command) }
    }

    private func actionItem(_ title: String, enabled: Bool, _ run: @escaping @MainActor () -> Void) -> NSMenuItem {
        let action = MapMenuAction(run)
        let item = NSMenuItem(title: title, action: #selector(MapMenuAction.act(_:)), keyEquivalent: "")
        item.target = action
        // A menu item holds its target weakly: this keeps it.
        item.representedObject = action
        item.isEnabled = enabled
        return item
    }

    private func submenu(_ title: String, _ menu: NSMenu, enabled: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        item.isEnabled = enabled
        return item
    }
}

extension MindMapController: NSPopoverDelegate {}

/// What a right-click menu's item does when chosen.
@MainActor
private final class MapMenuAction: NSObject {
    let run: @MainActor () -> Void

    init(_ run: @escaping @MainActor () -> Void) {
        self.run = run
    }

    @objc func act(_ sender: Any?) { run() }
}
