import AppKit

/// How a map is being looked at: as a map or as an outline, the whole of
/// it or one branch alone, and what Find marks. None of it is in the
/// document, none of it is a step, and none of it is a reason to save.
struct MapViewState: Equatable {
    var isOutline = false
    /// The topic shown as if it were the whole map.
    var branch: String?
    var isFinding = false
    var findText = ""
    /// The topics Find marks, in the map's order, and the same as a set
    /// for the canvas to ask of every topic it draws.
    var found: [String] = []
    var foundSet: Set<String> = []
    var foundIndex: Int?
    /// The find field is to take the keyboard as soon as it is in a window:
    /// Find was chosen before the bar had put it there.
    var wantsFindKeyboard = false
}

// Three ways of looking at a map, none of them stored in it: the outline,
// which is the same map as a list; one branch shown as if it were the whole
// map; and Find, which marks topics and goes to each in turn.
//
// Each changes only what the layout is made from (`relayout` asks `branch`
// and `isOutline`) and what the pane shows, so the selection, the steps to
// undo and everything the map holds carry across. With a branch alone the
// layout holds only that branch, so what asks the layout, hit testing,
// Select All, the arrow keys and drops, knows nothing else; what asks the
// document is kept from reaching past the branch's own topic here.
extension MindMapController {
    /// How far in from the pane's top left the outline's first row is.
    static let outlineInset: CGFloat = 20
    /// The same from the top while a branch is shown alone, whose button
    /// is over the pane's top left.
    static let outlineInsetUnderButton: CGFloat = 56
    /// The wash behind a found topic's text, and behind the one gone to.
    static let foundWash: CGFloat = 0.35
    static let currentFoundWash: CGFloat = 0.7

    var isOutline: Bool { viewState.isOutline }
    var branch: String? { viewState.branch }
    var found: [String] { viewState.found }
    var foundIndex: Int? { viewState.foundIndex }
    var isFinding: Bool { viewState.isFinding }

    func setUpViews() {
        findField.owner = self
        findField.delegate = self
        findField.target = self
        findField.action = #selector(findFieldChanged(_:))
        wholeMapButton.target = self
        wholeMapButton.action = #selector(wholeMapClicked(_:))
        wholeMapButton.isHidden = true
        wholeMapButton.setFrameOrigin(NSPoint(x: 12, y: 12))
        // Under the slash menu and a note's sheet, which are put above it.
        floatingView.addSubview(wholeMapButton, positioned: .below, relativeTo: nil)
    }

    // MARK: What the layout is made from

    /// The width the outline is laid out at: the pane's, less 20 each side.
    var outlineWidth: CGFloat {
        let pane = scrollView.contentSize.width
        return (pane > 1 ? pane : 800) - 2 * Self.outlineInset
    }

    /// The pane changed size: the outline is laid out again, only when its
    /// width really changed.
    func paneWidthMayHaveChanged() {
        guard isOutline, let laid = layout.outlineWidth, abs(laid - outlineWidth) >= 0.5 else { return }
        relayout()
    }

    /// Before the map is laid out: a branch whose topic has gone, by any
    /// change, is no longer shown, and what Find marks is found again in
    /// the map as it now is. True when the branch went.
    func viewsWillLayout() -> Bool {
        var lost = false
        if let id = branch, document.topics[id] == nil || id == document.rootID {
            viewState.branch = nil
            applyViewportMode()
            lost = true
        }
        if isFinding { refind() }
        return lost
    }

    /// After the map is laid out: with a branch alone, nothing outside it
    /// stays selected, where a key could act on what cannot be seen. When
    /// the branch went, the whole map is shown as an old map opens.
    func viewsDidLayout(lostBranch: Bool) {
        if let id = branch {
            let inBranch = Set([id] + document.descendants(of: id))
            let kept = selection.filter { item in
                if inBranch.contains(item) || layout.boundaries[item] != nil { return true }
                return document.relations.contains { $0.id == item && layout.frames[$0.from] != nil && layout.frames[$0.to] != nil }
            }
            if kept != selection { select(kept) }
        }
        if lostBranch {
            viewport.placeFresh()
            bringSelectionIntoView()
        }
    }

    /// The pane as each view wants it: a map zooms and is endless; the
    /// outline is a list that does not zoom. The button back to the whole
    /// map shows while a branch is shown alone.
    func applyViewportMode() {
        viewport.allowsZoom = !isOutline
        let top = branch == nil ? Self.outlineInset : Self.outlineInsetUnderButton
        viewport.listInset = isOutline ? CGSize(width: Self.outlineInset, height: top) : nil
        wholeMapButton.isHidden = branch == nil
    }

    /// Another map is shown: as a map, whole, with nothing found.
    func resetViews() {
        endFinding()
        guard isOutline || branch != nil else { return }
        viewState.isOutline = false
        viewState.branch = nil
        applyViewportMode()
    }

    /// Show a map again as it was left: as a map or an outline, and its
    /// branch alone if that topic is still there. Where the reader was is
    /// put back after this.
    func restoreViews(isOutline outline: Bool, branch id: String?) {
        viewState.isOutline = outline
        viewState.branch = id.flatMap { document.topics[$0] != nil && $0 != document.rootID ? $0 : nil }
        applyViewportMode()
        relayout()
    }

    /// Scroll as little as brings the first topic selected into view.
    func bringSelectionIntoView() {
        guard let id = layout.order.first(where: selection.contains), let frame = layout.frames[id] else { return }
        viewport.show(frame)
    }

    // MARK: The outline

    /// The outline, or back to the map. The outline's first row is at its
    /// top left; the map is fitted as an old map opens. The selection stays,
    /// and is brought into view; a title being typed keeps its caret.
    func setOutline(_ on: Bool) {
        guard on != isOutline else { return }
        viewState.isOutline = on
        applyViewportMode()
        relayout()
        viewport.placeFresh()
        bringSelectionIntoView()
    }

    /// A topic can be dropped, pasted or made floating where it stays in
    /// sight: not in the outline, which goes by rows, and not with a branch
    /// alone, of which floating topics are no part.
    var letsTopicsFloat: Bool {
        !layout.isOutline && branch == nil
    }

    /// A key in the outline with no caret, or `nil` for one that is the
    /// map's as everywhere: Return, Delete, Option with the arrows, `/` and
    /// letters.
    func outlineKey(_ event: NSEvent, modifiers: NSEvent.ModifierFlags) -> Bool? {
        guard layout.isOutline else { return nil }
        switch (event.keyCode, modifiers) {
        case (125, []), (126, []):  // Down, Up
            goToRow(by: event.keyCode == 125 ? 1 : -1)
        case (124, []):  // Right unfolds.
            if isEditable, let id = selectedTopic, document.topics[id]?.folded == true {
                change { $0.setFolded([id], false) }
            }
        case (123, []):  // Left folds, and then goes to the parent.
            guard let id = selectedTopic else { return true }
            if isEditable, id != document.rootID, document.topics[id]?.folded == false, !(document.childOrder[id] ?? []).isEmpty {
                change { $0.setFolded([id], true) }
            } else if let parent = document.topics[id]?.parent, let frame = layout.frames[parent] {
                select([parent])
                viewport.show(frame)
            }
        case (48, []), (48, [.shift]):  // Tab in, Shift-Tab out
            if let id = selectedTopic { moveRow(id, outward: modifiers == [.shift]) }
        default:
            return nil
        }
        return true
    }

    /// The row `step` before or after the selection: after the last of it
    /// going down, before the first going up, and the first or the last
    /// row with nothing selected.
    private func goToRow(by step: Int) {
        let rows = layout.order
        guard !rows.isEmpty else { return }
        let at: Int
        if step > 0 {
            at = rows.lastIndex(where: selection.contains).map { min($0 + 1, rows.count - 1) } ?? 0
        } else {
            at = rows.firstIndex(where: selection.contains).map { max($0 - 1, 0) } ?? rows.count - 1
        }
        select([rows[at]])
        if let frame = layout.frames[rows[at]] { viewport.show(frame) }
    }

    /// Whether a row can move in under the one above, or out after its
    /// parent, staying inside what is shown: the root shown never moves,
    /// and nothing moves out of it.
    func canMoveRow(_ id: String, outward: Bool) -> Bool {
        guard isEditable, document.topics[id] != nil, id != branch else { return false }
        return !outward || document.topics[id]?.parent != branch
    }

    /// Tab and Shift-Tab on a row, with or without the caret in it: a step,
    /// and the row stays in view. Typing goes on in it.
    func moveRow(_ id: String, outward: Bool) {
        guard canMoveRow(id, outward: outward) else { return }
        change { outward ? $0.outdent(id) : $0.indent(id) }
        if let frame = layout.frames[id] { viewport.show(frame) }
    }

    // MARK: One branch alone

    /// Show one topic and what is under it as if it were the whole map.
    func showBranch(_ id: String) {
        guard document.topics[id] != nil, id != document.rootID else { return }
        viewState.branch = id
        applyViewportMode()
        relayout()
        viewport.placeFresh()
        bringSelectionIntoView()
    }

    func showWholeMap() {
        guard branch != nil else { return }
        viewState.branch = nil
        applyViewportMode()
        relayout()
        viewport.placeFresh()
        bringSelectionIntoView()
    }

    @objc func wholeMapClicked(_ sender: Any?) {
        perform(.showWholeMap)
    }

    // MARK: Find

    /// Find in Mind Map: the bar shows its field, and the keyboard goes to it.
    func beginFinding() {
        viewState.isFinding = true
        if findFieldHasKeyboard {
            findField.selectText(nil)
            return
        }
        viewState.wantsFindKeyboard = true
        giveFindFieldTheKeyboard()
    }

    /// The field is in a window: given the keyboard, if Find asked for it.
    func giveFindFieldTheKeyboard() {
        guard viewState.wantsFindKeyboard, let window = findField.window else { return }
        viewState.wantsFindKeyboard = false
        window.makeFirstResponder(findField)
    }

    /// The find field, or the text it is typed in, has the keyboard.
    var findFieldHasKeyboard: Bool {
        guard let responder = findField.window?.firstResponder else { return false }
        return responder === findField || (responder as? NSTextView)?.delegate === findField
    }

    /// Mark every topic whose title, labels or note hold the text, without
    /// regard to case or accents, in the map's order. Nothing for no text.
    func find(_ text: String) {
        viewState.isFinding = true
        if findField.stringValue != text { findField.stringValue = text }
        viewState.findText = text
        viewState.foundIndex = nil
        refind()
        canvas.needsDisplay = true
    }

    /// Find the same text again in the map as it now is, keeping the one
    /// gone to if it is still found.
    func refind() {
        let text = viewState.findText.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = foundIndex.flatMap { found.indices.contains($0) ? found[$0] : nil }
        let now = text.isEmpty ? [] : findOrder().filter { holds(text, $0) }
        if now != viewState.found {
            viewState.found = now
            viewState.foundSet = Set(now)
            canvas.needsDisplay = true
        }
        let index = current.flatMap(now.firstIndex(of:))
        if index != viewState.foundIndex { viewState.foundIndex = index }
    }

    /// Every topic Find looks in, folded or not, in the outline's order:
    /// the root shown and what is under it, and then the floating topics
    /// when the whole map is shown.
    private func findOrder() -> [String] {
        var order: [String] = []
        var seen = Set<String>()
        let tops = branch.map { [$0] } ?? [document.rootID] + document.floating
        for top in tops where document.topics[top] != nil {
            var stack = [top]
            while let id = stack.popLast() {
                guard seen.insert(id).inserted else { continue }
                order.append(id)
                let under = (document.childOrder[id] ?? []).filter { document.topics[$0] != nil }
                stack.append(contentsOf: MapLayout.outlineRows(under, in: document).reversed())
            }
        }
        return order
    }

    /// Whether a topic's title, as it is drawn, one of its labels, or its
    /// note's words hold the text.
    private func holds(_ text: String, _ id: String) -> Bool {
        guard let topic = document.topics[id] else { return false }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        func has(_ words: String) -> Bool { words.range(of: text, options: options) != nil }
        let title = topic.title.isEmpty ? measurer.shownName(of: topic)?.name ?? "" : MindMapDocument.plainText(topic.title)
        return has(title) || topic.labels.contains(where: has) || (!topic.note.isEmpty && has(BoardDocument.plainText(of: topic.note)))
    }

    /// Go to the next topic found, or the one before, round from the last
    /// to the first. What is open is settled first, as for a command.
    func findNext(backward: Bool = false) {
        host?.mindMapWillBeUsed(self)
        closeMenu()
        closeNote()
        settlePanel()
        endTyping()
        guard !found.isEmpty else { return }
        let count = found.count
        let index = foundIndex.map { (($0 + (backward ? -1 : 1)) % count + count) % count } ?? (backward ? count - 1 : 0)
        viewState.foundIndex = index
        go(to: found[index])
    }

    /// Unfold what hides a topic, select it and bring it into view. The
    /// unfolding is no step and is not saved by itself: it is the reader's
    /// way of looking, until the next change saves the map as it is. On a
    /// map in the trash it is never saved, as nothing is.
    private func go(to id: String) {
        var hidden: [String] = []
        for above in document.ancestors(of: id) {
            if document.topics[above]?.folded == true { hidden.append(above) }
            if above == branch { break }
        }
        if !hidden.isEmpty {
            changeQuietly { document in
                for above in hidden { document.topics[above]?.folded = false }
            }
        }
        select([id])
        if let frame = layout.frames[id] { viewport.show(frame) }
        canvas.needsDisplay = true
    }

    /// Done, or Escape in the field: nothing is marked, and the keyboard,
    /// if the field had it, goes back to the canvas, where the topic gone
    /// to last is selected.
    func endFinding() {
        let hadKeyboard = findFieldHasKeyboard
        let wasFinding = isFinding || !found.isEmpty
        viewState.isFinding = false
        viewState.wantsFindKeyboard = false
        viewState.findText = ""
        if wasFinding {
            viewState.found = []
            viewState.foundSet = []
            viewState.foundIndex = nil
            canvas.needsDisplay = true
        }
        // Emptied before the field lets go of the keyboard, which sends
        // its action with what it held.
        if !findField.stringValue.isEmpty { findField.stringValue = "" }
        if hadKeyboard { canvas.window?.makeFirstResponder(canvas) }
    }

    /// The wash behind a topic's text: one found, and stronger for the one
    /// gone to. `nil` for the rest.
    func findWash(of id: String) -> CGFloat? {
        guard viewState.foundSet.contains(id) else { return nil }
        let current = foundIndex.flatMap { found.indices.contains($0) ? found[$0] : nil }
        return current == id ? Self.currentFoundWash : Self.foundWash
    }

    /// What the bar says beside the field.
    var foundCount: String {
        guard !viewState.findText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
        guard !found.isEmpty else { return "No matches" }
        if let index = foundIndex { return "\(index + 1) of \(found.count)" }
        return found.count == 1 ? "1 match" : "\(found.count) matches"
    }

    /// A key typed in the find field, before the field sees it: Return
    /// goes to the next, Shift-Return to the one before, Escape is Done,
    /// and Tab keeps the keyboard in the field. Every other key is the
    /// field's own. False for a key the field is to have.
    func findKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let plain = modifiers.isSubset(of: [.shift])
        switch event.keyCode {
        case 36, 76:  // Return, Enter
            guard plain else { return false }
            findNext(backward: modifiers.contains(.shift))
            return true
        case 53:  // Escape
            guard modifiers.isEmpty else { return false }
            endFinding()
            return true
        case 48:  // Tab
            return plain
        default:
            return false
        }
    }

    /// The field took the keyboard: the map is about to be worked on, as
    /// when the canvas takes it.
    func findFieldDidFocus() {
        host?.mindMapWillBeUsed(self)
        host?.mindMapDidFocus(self)
    }

    /// The field's text changed: typed, or emptied by its cancel button.
    /// Not once finding is over, when the field letting go of the keyboard
    /// still says what it held.
    @objc func findFieldChanged(_ sender: Any?) {
        guard isFinding, findField.stringValue != viewState.findText else { return }
        find(findField.stringValue)
    }
}

extension MindMapController: NSSearchFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        guard notification.object as AnyObject? === findField else { return }
        findFieldChanged(findField)
    }
}

// MARK: The find field

/// The bar's field for Find in Mind Map. The map keeps it, so that it is the
/// same field however often the bar shows it, and so that the keys it takes
/// before its text does are the map's to say.
final class MapFindField: NSSearchField {
    weak var owner: MindMapController?

    override class var cellClass: AnyClass? {
        get { MapFindFieldCell.self }
        set {}
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        placeholderString = "Find in Map"
        sendsSearchStringImmediately = true
        setFrameSize(NSSize(width: 220, height: 22))
        (cell as? MapFindFieldCell)?.editor.onKey = { [weak self] event in self?.owner?.findKey(event) ?? false }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        owner?.giveFindFieldTheKeyboard()
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { owner?.findFieldDidFocus() }
        return became
    }
}

/// Gives the find field its own text to be typed in, which hears a key
/// before the field does.
final class MapFindFieldCell: NSSearchFieldCell {
    let editor = MapFindEditor.make()

    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        editor
    }
}

/// The text the find field is typed in. Return, Escape and Tab are asked
/// of `onKey` first, except while an input method is composing, when
/// Return only confirms the composition.
final class MapFindEditor: NSTextView {
    var onKey: ((NSEvent) -> Bool)?

    static func make() -> MapFindEditor {
        let editor = MapFindEditor(frame: .zero)
        editor.isFieldEditor = true
        editor.allowsUndo = true
        editor.isRichText = false
        return editor
    }

    override func keyDown(with event: NSEvent) {
        if !hasMarkedText(), onKey?(event) == true { return }
        super.keyDown(with: event)
    }
}

// MARK: The button back to the whole map

/// `‹ Whole Map`, at the top left of the pane while a branch is shown
/// alone: a capsule on the control background with a hairline edge, which
/// stays where it is as the map moves and is not magnified with it.
final class WholeMapButton: NSButton {
    static let words = "‹ Whole Map"
    static let font = NSFont.systemFont(ofSize: 12, weight: .medium)
    static let height: CGFloat = 24

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        title = Self.words
        isBordered = false
        refusesFirstResponder = true
        let width = ceil(NSAttributedString(string: Self.words, attributes: [.font: Self.font]).size().width)
        setFrameSize(NSSize(width: width + 24, height: Self.height))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let hairline = 1 / max(window?.backingScaleFactor ?? 2, 1)
        let shape = bounds.insetBy(dx: hairline / 2, dy: hairline / 2)
        let capsule = NSBezierPath(roundedRect: shape, xRadius: shape.height / 2, yRadius: shape.height / 2)
        NSColor.controlBackgroundColor.setFill()
        capsule.fill()
        if isHighlighted {
            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            capsule.fill()
        }
        capsule.lineWidth = hairline
        NSColor.separatorColor.setStroke()
        capsule.stroke()
        let words = NSAttributedString(string: Self.words, attributes: [.font: Self.font, .foregroundColor: NSColor.labelColor])
        let size = words.size()
        words.draw(at: CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}
