import AppKit

/// The one text view a mind map's titles are typed in: a topic's, a
/// boundary's, or a relationship's words. The canvas draws every title
/// itself, and this view is moved to the one with the caret, so typing,
/// selection, spelling, dictation and input methods behave as they do
/// everywhere else on the Mac.
///
/// It is set up as a block's text view is, and holds the title with the
/// marks a table's cell has. It keeps a history of its own for the typing
/// in one title, which the map's own history takes over from when it has
/// nothing left. Everything else it asks of the map it belongs to.
@MainActor
final class TopicTextView: NSTextView {
    weak var owner: MindMapController?

    static func make() -> TopicTextView {
        // Asked for by name: a subclass made with a plain frame gets the
        // older text engine.
        let view = TopicTextView(usingTextLayoutManager: true)
        view.frame = NSRect(x: 0, y: 0, width: 100, height: 20)
        view.drawsBackground = false
        view.isRichText = true
        view.importsGraphics = false
        // Its own history, which the map hands it through its delegate.
        view.allowsUndo = true
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        // The width a title wraps at is the one it was measured at, which
        // the map sets.
        view.textContainer?.widthTracksTextView = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticDataDetectionEnabled = false
        view.usesFontPanel = false
        view.usesRuler = false
        view.usesFindBar = false
        view.isEditable = true
        view.isSelectable = true
        view.isAutomaticQuoteSubstitutionEnabled = true
        view.isAutomaticDashSubstitutionEnabled = true
        view.isAutomaticTextReplacementEnabled = true
        view.isAutomaticSpellingCorrectionEnabled = true
        view.isContinuousSpellCheckingEnabled = true
        view.isGrammarCheckingEnabled = false
        return view
    }

    // MARK: The text, put back

    /// Put the whole text in place of what is there, with a selection, as
    /// one step of this view's history: what a mark typed as Markdown, or
    /// chosen with a key, does to the text. Undone, the text is as it was.
    func replaceAll(with text: NSAttributedString, selecting range: NSRange) {
        guard let storage = textStorage else { return }
        let previous = NSAttributedString(attributedString: storage)
        let previousRange = selectedRange()
        breakUndoCoalescing()
        undoManager?.registerUndo(withTarget: self) { view in
            MainActor.assumeIsolated { view.replaceAll(with: previous, selecting: previousRange) }
        }
        storage.setAttributedString(text)
        setSelectedRange(NSRange(location: min(range.location, storage.length), length: 0))
        if range.length > 0, range.upperBound <= storage.length { setSelectedRange(range) }
        // Changed from here, not by the keyboard: no notice is sent.
        owner?.titleDidChange()
    }

    // MARK: Keys and commands

    override func keyDown(with event: NSEvent) {
        // Held down, Tab and Return would make a topic at every repeat.
        if event.isARepeat, [36, 48, 76].contains(event.keyCode) { return }
        super.keyDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        // Another view of the map hands over what it holds before anything
        // is typed here.
        if became { owner?.titleDidFocus() }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        // The keyboard went somewhere else: the typing ends as Escape
        // ends it. The map ending it itself is not told again.
        if resigned { owner?.textViewLostKeyboard() }
        return resigned
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Every view in the window is offered a key equivalent. Only the
        // one being typed in answers.
        guard window?.firstResponder === self, let owner, let key = event.charactersIgnoringModifiers?.lowercased() else {
            return super.performKeyEquivalent(with: event)
        }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        switch (key, flags) {
        case ("z", [.command]): owner.undoInTitle()
        case ("z", [.command, .shift]): owner.redoInTitle()
        case ("b", [.command]): owner.toggleInTitle(.bold)
        case ("i", [.command]): owner.toggleInTitle(.italic)
        case ("u", [.command]): owner.toggleInTitle(.underline)
        case ("e", [.command]): owner.toggleInTitle(.code)
        case ("x", [.command, .shift]): owner.toggleInTitle(.strike)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    /// The Format menu's marks. A title holds no blocks, and has a link of
    /// its own and markers for emoji, so the rest are not a title's.
    @objc func applyEditorFormat(_ sender: Any?) {
        guard let request = sender as? FormatRequest, case .mark(let mark) = request.format else { return }
        owner?.toggleInTitle(mark)
    }

    // The Edit menu's Undo and Redo arrive here: this view's history while
    // it has any, and then the map's.
    @objc func undo(_ sender: Any?) { owner?.undoInTitle() }
    @objc func redo(_ sender: Any?) { owner?.redoInTitle() }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        // The same answers the keys and the map's commands read.
        case #selector(undo(_:)): return owner?.canUndoNow ?? false
        case #selector(redo(_:)): return owner?.canRedoNow ?? false
        // The map's clipboard, not the one the text view would look at.
        case #selector(paste(_:)), #selector(pasteAsPlainText(_:)):
            guard let owner else { return super.validateUserInterfaceItem(item) }
            return isEditable && owner.pasteboard.availableType(from: [.string]) != nil
        default: return super.validateUserInterfaceItem(item)
        }
    }

    // A title takes what is pasted as words in its own type, on one line:
    // the marks of somewhere else are not a title's, and a line break in
    // it would only be a space as the map reads it. It reads the map's
    // clipboard, which is the system's unless a test gives it another.
    override func paste(_ sender: Any?) {
        guard let owner else { return super.pasteAsPlainText(sender) }
        guard let text = owner.pasteboard.string(forType: .string) else { return }
        let line = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines).joined(separator: " ")
        guard !line.isEmpty else { return }
        // A step of its own in the title's history, not part of the typing.
        breakUndoCoalescing()
        insertText(line, replacementRange: selectedRange())
        breakUndoCoalescing()
    }

    override func pasteAsPlainText(_ sender: Any?) {
        paste(sender)
    }

    // What is copied or cut in a title goes to the map's clipboard too.
    override func copy(_ sender: Any?) {
        guard let owner else { return super.copy(sender) }
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage, range.upperBound <= storage.length else { return }
        let words = storage.attributedSubstring(from: range)
        let board = owner.pasteboard
        board.clearContents()
        if let rtf = words.rtf(from: NSRange(location: 0, length: words.length)) { board.setData(rtf, forType: .rtf) }
        board.setString(words.string, forType: .string)
    }

    override func cut(_ sender: Any?) {
        guard owner != nil, selectedRange().length > 0 else { return super.cut(sender) }
        copy(sender)
        delete(sender)
    }

    // Only text is dropped into a title.
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [.string] }
}
