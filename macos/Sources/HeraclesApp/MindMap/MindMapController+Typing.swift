import AppKit

// Typing a title.
//
// The canvas draws every title itself. The one with the caret is typed in
// the map's one text view, which is put over the title, in its type, and
// moved and grown as the map is laid out round it. What is typed goes into
// the map at every keystroke, with no step of its own, so that what is
// saved always has it; when the typing ends it becomes one step, and a
// topic just made and the first title typed into it are one step together.
// While the caret is in a title, Undo undoes the typing there first.
extension MindMapController {
    /// The room a relationship's words are typed in, centred on its curve.
    static let relationTitleWidth: CGFloat = 160
    /// The type of a boundary's title and of a relationship's words, as the
    /// canvas draws them.
    static let boundaryTitleFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
    static let relationTitleFont = NSFont.systemFont(ofSize: 11)

    // MARK: The caret arriving

    /// Put the caret in the title of a topic, a boundary or a relationship:
    /// at the end of it, or at the place nearest `point` of the map. With
    /// `text`, that is typed in place of the whole title. `isNew` is for a
    /// topic just made in a step begun for it.
    func beginTyping(_ id: String, replacingWith text: String? = nil, at point: CGPoint? = nil, isNew: Bool = false) {
        guard isEditable, titleRect(of: id) != nil else { return }
        // The keys are the title's now: a menu opened with no caret is not,
        // and a note or a panel open is settled before the caret goes anywhere.
        closeMenu()
        closeNote()
        settlePanel()
        if typing != id {
            endTyping()
            // Ending one typing can take an empty topic away and change
            // the map: the title must still be there to type in.
            guard titleRect(of: id) != nil else { return }
            select([id])
            typingWordsPlace = relationWordsPlace(of: id)
            typing = id
            typingIsNew = isNew && document.topics[id] != nil
            typingOwnsStep = typingIsNew
            typingStart = title(of: id) ?? []
            typingBefore = typingOwnsStep ? nil : document
            compositionWasKept = false
            typingUndoManager.removeAllActions()
            showTitle(of: id)
            textView.isHidden = false
            canvas.needsDisplay = true
        }
        canvas.window?.makeFirstResponder(textView)
        let length = textView.textStorage?.length ?? 0
        if let point {
            let index = textView.characterIndexForInsertion(at: textView.convert(point, from: canvas))
            textView.setSelectedRange(NSRange(location: min(max(index, 0), length), length: 0))
        } else {
            textView.setSelectedRange(NSRange(location: length, length: 0))
        }
        updateTypingAttributes()
        if let text {
            textView.insertText(text, replacementRange: NSRange(location: 0, length: length))
        }
    }

    /// The title of a topic, a boundary or a relationship. `nil` for none
    /// of them.
    func title(of id: String) -> [JSONValue]? {
        if let topic = document.topics[id] { return topic.title }
        if let boundary = document.boundaries.first(where: { $0.id == id }) { return boundary.title }
        return document.relations.first { $0.id == id }?.title
    }

    /// The size of a relationship's words as the canvas draws them; `nil`
    /// for none.
    func relationWordsSize(_ relation: MapRelation) -> CGSize? {
        let words = MindMapDocument.plainText(relation.title)
        guard !words.isEmpty else { return nil }
        return NSAttributedString(string: words, attributes: [.font: Self.relationTitleFont]).size()
    }

    /// Where along its curve a relationship's words go, for the size they
    /// have now: see `MapLayout.wordsFraction`. `nil` for anything else, or
    /// a relationship that does not show.
    func relationWordsPlace(of id: String) -> CGFloat? {
        guard !layout.isOutline, let relation = document.relations.first(where: { $0.id == id }),
            let curve = layout.curve(of: relation)
        else { return nil }
        if let kept = layout.words[id] { return kept.place }
        // No words yet: where a line of them would go.
        let size = relationWordsSize(relation) ?? CGSize(width: 0, height: ceil(EditorTheme.lineHeight(of: Self.relationTitleFont)))
        return layout.wordsFraction(on: curve, size: size)
    }

    /// Where a title is typed, in the map's coordinates: over a topic's
    /// text, over a boundary's title strip, or across a relationship's
    /// curve where its words go, the place they had when the caret arrived.
    /// `nil` for one that does not show.
    func titleRect(of id: String) -> CGRect? {
        if let frame = layout.frames[id], let box = box(of: id) {
            return box.text.offsetBy(dx: frame.minX, dy: frame.minY)
        }
        guard !layout.isOutline else { return nil }
        if let rect = layout.boundaries[id] {
            let padding = MapMetrics.standard.boundaryPadding
            let space = MapMetrics.standard.boundaryTitleSpace
            let height = ceil(EditorTheme.lineHeight(of: Self.boundaryTitleFont))
            // With no title the strip is not there yet: the title is typed
            // where it will be.
            guard layout.titledBoundaries.contains(id) else {
                return CGRect(x: rect.minX + padding, y: rect.minY, width: max(rect.width - 2 * padding, 1), height: space)
            }
            return CGRect(x: rect.minX + padding, y: rect.minY + (space + padding - height) / 2,
                          width: max(rect.width - 2 * padding, 1), height: height)
        }
        guard let relation = document.relations.first(where: { $0.id == id }), let curve = layout.curve(of: relation)
        else { return nil }
        let place = (typing == id ? typingWordsPlace : nil) ?? relationWordsPlace(of: id) ?? 0.5
        let middle = curve.point(at: place)
        let height = ceil(EditorTheme.lineHeight(of: Self.relationTitleFont))
        return CGRect(x: middle.x - Self.relationTitleWidth / 2, y: middle.y - height / 2, width: Self.relationTitleWidth,
                      height: height)
    }

    /// The type and colour a title is typed in: its level's, in the colour
    /// the canvas draws it in.
    private func titleStyle(of id: String) -> (font: NSFont, color: NSColor) {
        guard document.topics[id] != nil else {
            let isBoundary = document.boundaries.contains { $0.id == id }
            return (isBoundary ? Self.boundaryTitleFont : Self.relationTitleFont, .secondaryLabelColor)
        }
        let look = MapLook.named(document.look)
        let level = measurer.level(of: id, in: document, outline: layout.isOutline)
        let style = look.style(for: level)
        guard style.fill == .solid else { return (style.font, .labelColor) }
        let colour = look.usesColor ? document.color(of: id)?.nsColor ?? .systemGray : .labelColor
        let fill = level == .centre && look.usesColor ? NSColor.controlAccentColor : colour
        return (style.font, MindMapCanvasView.textColor(on: fill, in: canvas.effectiveAppearance))
    }

    /// The title as the text view shows it: without the grey placeholder,
    /// which is not drawn while its topic has the caret.
    private func attributedTitle(of id: String) -> NSAttributedString {
        let style = titleStyle(of: id)
        return EditorTheme.attributedString(RichText(inline: title(of: id) ?? []), font: style.font, color: style.color,
                                            paragraph: .default)
    }

    /// Put a title in the text view, and the text view over it.
    private func showTitle(of id: String) {
        textView.textStorage?.setAttributedString(attributedTitle(of: id))
        placeTextView(restyling: false)
    }

    /// Move the text view to where the title with the caret now is, the
    /// size it was measured at. `restyling` puts the title in again in its
    /// type and colour, after a change that did not come from typing it.
    func placeTextView(restyling: Bool) {
        guard let id = typing, let rect = titleRect(of: id) else { return }
        if restyling, !textView.hasMarkedText(), let storage = textView.textStorage {
            let wanted = attributedTitle(of: id)
            if !storage.isEqual(to: wanted) {
                let selected = textView.selectedRange()
                storage.setAttributedString(wanted)
                textView.setSelectedRange(NSRange(location: min(selected.location, storage.length),
                                                  length: min(selected.length, max(storage.length - selected.location, 0))))
                updateTypingAttributes()
            }
        }
        // Wrapped at the width it was measured at, so that it breaks where
        // the canvas would draw it break; a little wider, for the caret.
        textView.textContainer?.size = NSSize(width: max(rect.width, 1), height: CGFloat.greatestFiniteMagnitude)
        var height = rect.height
        if let layout = textView.textLayoutManager {
            layout.ensureLayout(for: layout.documentRange)
            height = max(height, ceil(layout.usageBoundsForTextContainer.height))
        }
        let frame = CGRect(x: rect.minX, y: rect.minY, width: rect.width + 2, height: height)
        if textView.frame != frame { textView.frame = frame }
    }

    /// What is typed next is in the title's type, with the marks of what
    /// is before the caret.
    func updateTypingAttributes() {
        guard let id = typing, !textView.hasMarkedText() else { return }
        let range = textView.selectedRange()
        guard range.length == 0 else { return }
        let text = EditorTheme.richText(from: textView.attributedString())
        let style = titleStyle(of: id)
        textView.typingAttributes = EditorTheme.attributes(for: text.style(before: range.location), font: style.font,
                                                            color: style.color, paragraph: .default)
    }

    // MARK: The caret leaving

    /// The typing is over: what was typed is kept, the keyboard is the
    /// canvas's again, and the topic stays selected. A topic just made and
    /// left empty is taken away, with the step that made it.
    func endTyping() {
        finishTyping(removingEmptyNew: true)
    }

    /// True when a topic just made and left empty was taken away.
    @discardableResult
    func finishTyping(removingEmptyNew: Bool) -> Bool {
        guard let id = typing else { return false }
        // A composition still open is taken as it stands.
        if textView.hasMarkedText() { textView.unmarkText() }
        let ending = title(of: id) ?? []
        let wasNew = typingIsNew
        let ownsStep = typingOwnsStep
        let before = typingBefore
        let start = typingStart
        // The topic before it, worked out while it is still laid out; for
        // one that does not show, its nearest ancestor that does.
        var previous: String?
        if let at = layout.order.firstIndex(of: id) {
            previous = at > 0 ? layout.order[at - 1] : document.topics[id]?.parent
        } else {
            previous = document.ancestors(of: id).first { layout.frames[$0] != nil }
        }
        // The steps are settled before the keyboard is given back: taking
        // it can make the host read in another window's map.
        let removing = wasNew && removingEmptyNew && document.topics[id]?.hasNothing == true && isEditable
        if removing {
            // Undo afterwards must not bring the empty topic back.
            if !revertStep() { changeWithinStep { $0.remove([id]) } }
        } else if ownsStep {
            endStep()
        } else if let before, ending != start {
            recordStep(before)
        }
        stopTyping()
        if removing {
            select(previous.map { [$0] } ?? [])
            return true
        }
        select([id])
        if id == document.rootID, start.isEmpty, !ending.isEmpty, !centreWasTitled {
            centreWasTitled = true
            host?.mindMap(self, centreWasFirstTitled: MindMapDocument.plainText(ending))
        }
        return false
    }

    /// The document to store. A topic just made that still has nothing is
    /// left out, whether the caret rests in it or its panel or its note is open:
    /// ending either would take it away, and a save made meanwhile must
    /// not keep what the map will not.
    var jsonToSave: String {
        let unsettled = typing.flatMap { typingIsNew ? $0 : nil } ?? panelTopic ?? noteTopic
        guard let id = unsettled, let topic = document.topics[id], topic.hasNothing else { return json }
        var kept = document
        // A parent just made over a topic leaves that topic where it was.
        if document.childOrder[id]?.isEmpty == false {
            kept.removeKeepingChildren([id])
        } else {
            kept.remove([id])
        }
        return kept.json
    }

    /// Take the caret away and change nothing in the map: for a map about
    /// to be replaced, or a title that has gone.
    func stopTyping() {
        guard typing != nil else { return }
        typing = nil
        typingWordsPlace = nil
        typingIsNew = false
        typingOwnsStep = false
        typingBefore = nil
        typedCharacter = nil
        compositionWasKept = false
        typingUndoManager.removeAllActions()
        // The menu in the title goes with the caret.
        closeMenu()
        // Given back before the view is hidden, which would leave the
        // window with no one to type to. Only taken from the text view:
        // the keyboard somewhere else stays there.
        if !isLosingKeyboard, let window = canvas.window, window.firstResponder === textView {
            window.makeFirstResponder(canvas)
        }
        textView.isHidden = true
        canvas.needsDisplay = true
    }

    /// Make one step of what has been typed since the caret arrived, or
    /// since the last time this was done: before anything else is done to
    /// the map, so that undoing that leaves the typing.
    func commitTyping() {
        guard let id = typing else { return }
        let now = title(of: id) ?? []
        if typingOwnsStep {
            endStep()
        } else if let before = typingBefore, now != typingStart {
            recordStep(before)
        }
        typingOwnsStep = false
        typingBefore = document
        typingStart = now
    }

    /// A title as it is stored: written as the map writes it and read back
    /// as the map reads it. The text view holds more than is stored, and a
    /// document from elsewhere holds what is not written back as it came: a
    /// line break typed in bold is bold in the text view and is stored as a
    /// break with no marks; marks come back in one order, runs of one style
    /// as one run, and an empty run not at all. Two texts that differ only
    /// in such things are the same title, and are only ever compared here.
    private func asStored(_ text: RichText) -> RichText {
        RichText(inline: text.inlineJSON)
    }

    /// Whether the text view holds the title the map now holds for `id`,
    /// both taken as a title is stored.
    ///
    /// The text view is in step with the map in one of two ways, and each
    /// is asked for. Either the map was last written from it, at a
    /// keystroke: then what it holds, as stored, is the map's title. Or it
    /// was last written from the map, when the caret arrived or the title
    /// was put in again: then it holds what the map's title shows as, which
    /// is not always what is stored, since a text view gives back every
    /// kind of line end as one and nothing for an object character that
    /// stands for no node. Only when neither is so does the text hold
    /// something the map has not got.
    func textViewHoldsTitle(of id: String) -> Bool {
        guard let title = title(of: id) else { return false }
        let held = asStored(EditorTheme.richText(from: textView.attributedString()))
        if held == asStored(RichText(inline: title)) { return true }
        return held == asStored(EditorTheme.richText(from: attributedTitle(of: id)))
    }

    /// Whether the text view holds something this view's own map does not
    /// yet hold: a keystroke on its way into the map. Asked before another
    /// view's map takes the place of this one's.
    var isTitleOnItsWay: Bool {
        guard let id = typing, title(of: id) != nil else { return false }
        return !textViewHoldsTitle(of: id)
    }

    /// Another view's map was read in while a title has the caret. A title
    /// that has gone ends the typing, and nothing is written. Otherwise the
    /// caret stays, and their title, which is the later one, is shown: a
    /// view reads another's map only when it has nothing unsaved, so
    /// whatever was typed here before is in theirs already or was changed
    /// there since. Only a keystroke `onItsWay`, in the text and not yet in
    /// this view's map when theirs was read, is kept over it; and so, once,
    /// is what an input method is composing, which is not to be broken into.
    /// `carried` is for a topic just made here that was made again in
    /// their map: its step was begun again, and is the typing's own.
    func typingWasRefreshed(onItsWay: Bool, carried: Bool) {
        guard let id = typing, let theirs = title(of: id) else {
            stopTyping()
            relayout()
            return
        }
        typingOwnsStep = carried
        typingBefore = carried ? nil : document
        typingStart = theirs
        let held = EditorTheme.richText(from: textView.attributedString())
        let composing = textView.hasMarkedText()
        // The same title as theirs, as a title is stored: nothing to choose.
        if textViewHoldsTitle(of: id) {
            relayout()
        } else if onItsWay || (composing && !compositionWasKept) {
            // Kept once: a composition left as it is gives way to the next
            // title read in, so that two at rest in two views do not write
            // over each other for ever. A keystroke is its own reason.
            if !onItsWay { compositionWasKept = true }
            isSyncingTitle = true
            changeWithoutStep { $0.setTitle(id, held.inlineJSON) }
            isSyncingTitle = false
            if title(of: id) == theirs { relayout() }
        } else {
            let selected = textView.selectedRange()
            // A composition that gives way is given up: the input method
            // is told so.
            if composing { textView.inputContext?.discardMarkedText() }
            compositionWasKept = false
            typedCharacter = nil
            relayout()
            // Their title is put in the text view, with the caret where it
            // was, or at the end if that is past it. It is there before the
            // marks of a composition are taken off, which says the text
            // changed: what is then put in the map is their title.
            if typing == id, let storage = textView.textStorage {
                let wanted = attributedTitle(of: id)
                if !storage.isEqual(to: wanted) { storage.setAttributedString(wanted) }
                if composing { textView.unmarkText() }
                let length = storage.length
                textView.setSelectedRange(NSRange(location: min(selected.location, length),
                                                  length: min(selected.length, max(length - selected.location, 0))))
                updateTypingAttributes()
                placeTextView(restyling: false)
            }
            // The title's own undo would undo to text that is no longer
            // anyone's.
            typingUndoManager.removeAllActions()
        }
        // The layout ends the typing of a title that no longer shows.
        if typing == id, !selection.contains(id) { select([id]) }
    }

    /// The title with the caret no longer shows: another view's map folded
    /// its topic away, or the outline, which draws no boundary and no
    /// relationship, was put in the map's place. The typing ends, keeping
    /// what was typed, as Escape ends it; a topic that does not show gives
    /// its place in the selection to its nearest ancestor that does. Asked
    /// at the end of every layout.
    func endTypingOutOfSight() {
        guard let id = typing, !isEndingUnseenTyping, titleRect(of: id) == nil else { return }
        isEndingUnseenTyping = true
        defer { isEndingUnseenTyping = false }
        endTyping()
    }

    // MARK: Every change in the text

    /// The text view changed by the keyboard: put what it holds in the map.
    func titleDidChange() {
        guard typing != nil else { return }
        // What an input method is composing has changed, if it was that.
        compositionWasKept = false
        // A letter typed is something done to the map: every other view
        // hands over first. Their map read in here finds this letter on its
        // way, and keeps it.
        othersHandOver()
        guard let id = typing, let storage = textView.textStorage else { return }
        var text = EditorTheme.richText(from: storage)
        let typed = typedCharacter
        typedCharacter = nil
        var caret: Int?
        var closed: TextMark?
        var checkbox = false
        // While an input method is composing, the text is not final.
        if !textView.hasMarkedText(), let typed, textView.selectedRange().length == 0 {
            let at = textView.selectedRange().location
            if "*_`~".contains(typed), let result = text.applyingInlineShortcut(caret: at) {
                text = result.text
                caret = result.caret
                closed = result.mark
            } else if typed == " ", document.topics[id] != nil, document.topics[id]?.check == nil,
                text.string == "[] " || text.string == "[ ] "
            {
                // A checkbox, typed at the start of a title with nothing
                // else in it yet. A topic with one already keeps the words.
                text = RichText()
                caret = 0
                checkbox = true
            } else if typed == " ", let linked = text.autolinked(caret: at) {
                text = linked
                caret = at
            }
        }

        // The text view's top left stays where it is in the pane while the
        // map is laid out again round it.
        let anchor = textView.frame.origin
        let visible = viewport.visible
        let scale = max(scrollView.magnification, CanvasViewport.zoomRange.lowerBound)
        let screen = CGPoint(x: (anchor.x - visible.minX) * scale, y: (anchor.y - visible.minY) * scale)

        let inline = text.inlineJSON
        isSyncingTitle = true
        changeWithoutStep { document in
            document.setTitle(id, inline)
            if checkbox, document.topics[id]?.check == nil { document.update([id]) { $0.check = .todo } }
        }
        isSyncingTitle = false

        if let caret {
            // The rule changed the text: the text view is given it again,
            // in its type, as a step of its own history.
            textView.replaceAll(with: attributedTitle(of: id), selecting: NSRange(location: caret, length: 0))
            if let closed {
                // The closing mark ended it: what is typed next does not
                // carry on in it.
                var style = text.style(before: textView.selectedRange().location)
                style[closed] = false
                let look = titleStyle(of: id)
                textView.typingAttributes = EditorTheme.attributes(for: style, font: look.font, color: look.color,
                                                                    paragraph: .default)
            }
        }
        placeTextView(restyling: false)
        if textView.frame.origin != anchor { viewport.keep(textView.frame.origin, at: screen) }
        // The menu opened with `/`: opened by the slash just typed, and
        // narrowed, moved or closed by every other change.
        if typed == "/", caret == nil, !textView.hasMarkedText() { openMenuInTitle() }
        updateMenuInTitle()
    }

    /// Turn a mark on or off for the selected words, or for what is typed
    /// next when nothing is selected.
    func toggleInTitle(_ mark: TextMark) {
        guard let id = typing, isEditable, !textView.hasMarkedText() else { return }
        let range = textView.selectedRange()
        let look = titleStyle(of: id)
        if range.length == 0 {
            var style = (textView.typingAttributes[.editorStyle] as? StyleBox)?.style ?? .plain
            if mark == .code {
                style = style.code ? TextStyle(other: style.other) : TextStyle(code: true, other: style.other)
            } else if !style.code {
                style[mark].toggle()
            }
            textView.typingAttributes = EditorTheme.attributes(for: style, font: look.font, color: look.color, paragraph: .default)
            return
        }
        var text = EditorTheme.richText(from: textView.attributedString())
        let words = range.location..<range.upperBound
        text.set(mark, !text.has(mark, in: words), in: words)
        textView.replaceAll(with: EditorTheme.attributedString(text, font: look.font, color: look.color, paragraph: .default),
                            selecting: range)
    }

    // MARK: Undo in a title

    // `canUndoNow` and `canRedoNow` are the one answer the keys, the Edit
    // menu and `canPerform` all read, so that what is offered and what is
    // done cannot differ: with nothing to do, every route does nothing.

    /// Undo has something to do: the title's own typing; a topic just made
    /// and left empty, which ending the typing takes away; a title changed
    /// since the caret arrived, which ending the typing makes a step; or a
    /// step of the map's.
    var canUndoNow: Bool {
        guard isEditable else { return false }
        if noteSheet != nil { return noteCanUndo }
        guard let id = typing else { return canUndo }
        if typingUndoManager.canUndo || canUndo { return true }
        let now = title(of: id) ?? []
        if typingIsNew, document.topics[id]?.hasNothing == true { return true }
        return !typingOwnsStep && typingBefore != nil && now != typingStart
    }

    /// Redo has something to do: the title's or the note's own typing, or a
    /// step of the map's. Typing forgets the map's redo, so that is only
    /// there while nothing has been typed since the caret arrived.
    var canRedoNow: Bool {
        guard isEditable else { return false }
        return (typing != nil && typingUndoManager.canRedo) || noteSheet?.editor.canRedo == true || canRedo
    }

    /// Undo with the caret in a title, by whatever route it comes: the
    /// typing there while there is any; then the typing ends, keeping what
    /// is left, and the map's step before is undone. A topic just made and
    /// left empty is taken away by that ending, which is the undoing, and
    /// nothing more is.
    func undoInTitle() {
        // An undo in a title is something done to the map, by whatever
        // route it comes: every other view hands over first.
        othersHandOver()
        guard canUndoNow else { return }
        if typingUndoManager.canUndo {
            typingUndoManager.undo()
            // The text view's own undo does not always say it changed.
            titleDidChange()
            return
        }
        guard !finishTyping(removingEmptyNew: true) else { return }
        undo()
    }

    /// Redo with the caret in a title: the typing there while there is any,
    /// and then the typing ends and the map's step is redone. Typing
    /// forgets the map's redo, so that is only there while nothing has been
    /// typed since the caret arrived.
    func redoInTitle() {
        othersHandOver()
        guard canRedoNow else { return }
        if typingUndoManager.canRedo {
            typingUndoManager.redo()
            titleDidChange()
            return
        }
        guard !finishTyping(removingEmptyNew: true) else { return }
        redo()
    }

    /// The text view lost the keyboard to something else: another pane,
    /// the sidebar, a field. The typing ends as Escape ends it, and the
    /// keyboard stays where it went.
    func textViewLostKeyboard() {
        // The map ending the typing itself has taken the caret first.
        guard typing != nil else { return }
        isLosingKeyboard = true
        endTyping()
        isLosingKeyboard = false
    }

    // MARK: Keys with the caret in a title

    /// Return, Tab, Shift-Return and Escape in a title.
    private func command(_ selector: Selector) -> Bool {
        guard let id = typing else { return false }
        let isTopic = document.topics[id] != nil
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            // With an input method composing, Return only confirms it.
            if textView.hasMarkedText() {
                textView.unmarkText()
                return true
            }
            let wasNew = typingIsNew
            let removed = finishTyping(removingEmptyNew: true)
            // A run of topics is typed with Return between them.
            if isTopic, wasNew, !removed { perform(.addSibling) }
            return true
        case #selector(NSResponder.insertTab(_:)) where isTopic && layout.isOutline:
            // In the outline Tab moves the row in, and the caret stays in it.
            moveRow(id, outward: false)
            return true
        case #selector(NSResponder.insertBacktab(_:)) where isTopic && layout.isOutline:
            moveRow(id, outward: true)
            return true
        case #selector(NSResponder.insertTab(_:)):
            // An empty topic just made is kept, to hold the child.
            finishTyping(removingEmptyNew: false)
            if isTopic { perform(.addChild) }
            return true
        case #selector(NSResponder.insertBacktab(_:)):
            // Shift-Tab would take the keyboard to another view.
            return true
        case #selector(NSResponder.insertLineBreak(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            textView.insertText("\n", replacementRange: textView.selectedRange())
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            endTyping()
            return true
        default:
            return false
        }
    }
}

extension MindMapController: NSTextViewDelegate {
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
        guard textView === self.textView, typing != nil, isEditable else { return false }
        let fromHistory = typingUndoManager.isUndoing || typingUndoManager.isRedoing
        typedCharacter = !fromHistory && range.length == 0 && replacementString?.count == 1 ? replacementString : nil
        return true
    }

    func textDidChange(_ notification: Notification) {
        guard notification.object as AnyObject? === textView else { return }
        titleDidChange()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard notification.object as AnyObject? === textView else { return }
        updateTypingAttributes()
        // The caret leaving the run after the slash closes the menu.
        updateMenuInTitle()
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard textView === self.textView else { return false }
        // While the menu is open, the arrows, Return, Tab and Escape are its own.
        if menu?.slash != nil, handleMenuCommand(commandSelector) { return true }
        return command(commandSelector)
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        view === textView ? typingUndoManager : nil
    }

    /// A click on a link in the title being typed. It is the map's to
    /// answer, as a click on one in a page being typed is the editor's: it
    /// goes through the gate a topic's own link goes through, which opens a
    /// web or mail address or a link to a note and nothing else. Left to
    /// itself the text view would hand any address at all to the system,
    /// and a title written by something else can hold any.
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard textView === self.textView else { return false }
        let href = (link as? URL)?.absoluteString ?? (link as? String) ?? ""
        if !href.isEmpty { host?.mindMap(self, open: href, beside: false) }
        return true
    }
}
