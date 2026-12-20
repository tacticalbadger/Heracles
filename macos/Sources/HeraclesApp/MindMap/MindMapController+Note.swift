import AppKit

// A topic's note, open in a sheet under its topic.
//
// The sheet is to an open note what the title's text view is to typing.
// What is typed goes into the topic's note at every change, with no step of
// its own, so that what is saved always has it; when the sheet closes, all
// that was typed in that visit is one step. Like a panel, an open note is
// settled before anything else changes the map or begins a step: the doors
// every route passes through close it first. A topic just made and given
// nothing lives while its note is open, with its step kept open, and goes
// if the note is left empty, as it would at Escape.
extension MindMapController {
    /// Between a topic and its note's sheet, on the screen.
    static let noteSheetGap: CGFloat = 6

    // MARK: Opening

    /// Open the note of a topic, closing any other first. A topic with no
    /// note on a map that cannot be changed has nothing to open.
    func openNote(of id: String) {
        openNote(of: id, holding: false)
    }

    /// `holding` is for a topic just made and given nothing, whose step is
    /// still open: it stays only if its note is given something.
    func openNote(of id: String, holding: Bool) {
        if noteSheet?.topicID == id { return }
        closeNote()
        guard let topic = document.topics[id], isEditable || !topic.note.isEmpty, let frame = layout.frames[id] else {
            if holding { settleHeldTopic(id) }
            return
        }
        if holding { noteTopic = id }
        select([id])
        // In sight, or the first scroll would close it again.
        viewport.show(frame)

        let sheet = TopicNoteSheet(topicID: id, controller: self)
        let editor = sheet.editor
        editor.isEditable = isEditable
        // A picture dropped on a note that cannot be changed is not taken.
        if !isEditable { editor.page.unregisterDraggedTypes() }
        // Escape closes the sheet, once the editor's slash menu has had it,
        // and the map has the keyboard again with the topic selected.
        editor.onEscape = { [weak self] in
            guard let self else { return false }
            closeNote()
            if document.topics[id] != nil { select([id]) }
            if let window = canvas.window, window.firstResponder !== canvas { window.makeFirstResponder(canvas) }
            return true
        }
        // With nothing of its own left to undo, the note hands on to the map.
        editor.outerUndo = OuterUndo(
            canUndo: { [weak self] in self?.canUndoNow ?? false }, undo: { [weak self] in self?.undo() },
            canRedo: { [weak self] in self?.canRedoNow ?? false }, redo: { [weak self] in self?.redo() })
        sheet.show(blocks: topic.note)

        setNoteSheet(sheet)
        noteBefore = document
        noteStart = topic.note
        noteCompositionWasKept = false
        // Under the menu opened with `/`, which is shown in front of everything.
        floatingView.addSubview(sheet, positioned: .below, relativeTo: menuView)
        placeNoteSheet()
        caretAtEnd(of: editor)
        watchKeyboard(for: sheet)
    }

    /// Put the caret after the last of the note's text. Not the editor's
    /// own way to its end, which begins a new line to write on: the note
    /// would grow a line each time it was opened.
    private func caretAtEnd(of editor: BlockEditorController) {
        let stops = editor.document.stops
        if let last = stops.last(where: \.hasText) {
            editor.select(.caret(last.id, last.text.length))
        } else if let last = stops.last, !(stops.count == 1 && last.kind == .paragraph) {
            // A note of only a picture or a rule: that is selected, and nothing is added.
            editor.select(.blocks([last.id]))
        } else {
            editor.focusEnd()
        }
    }

    // MARK: Closing

    /// Close the note that is open: what was typed in it since it opened is
    /// one step, and a topic just made that waited for it goes if the note
    /// is still empty. True when that topic was taken away. Called first by
    /// whatever is about to change the map, begin a step or take the
    /// keyboard elsewhere on it.
    @discardableResult
    func closeNote() -> Bool {
        finishNote(writing: true)
    }

    /// Close the note and write nothing: for a map about to be replaced,
    /// or a topic that has gone.
    func dropNote() {
        finishNote(writing: false)
    }

    @discardableResult
    private func finishNote(writing: Bool) -> Bool {
        guard let sheet = noteSheet else { return false }
        let id = sheet.topicID
        let before = noteBefore
        let start = noteStart
        let held = noteTopic == id
        setNoteSheet(nil)
        noteBefore = nil
        noteStart = []
        noteCompositionWasKept = false
        noteTopic = nil
        noteKeyboardWatch?.invalidate()
        noteKeyboardWatch = nil
        let editor = sheet.editor
        // Whether the keyboard was in the note, or in what the editor shows
        // over the map, before anything is done: only then is it given to
        // the map. Wherever else it is, it stays.
        let hadKeyboard = canvas.window.map { isNoteOwn($0.firstResponder, sheet: sheet) } ?? false
        editor.closeSlashMenu()
        // A link field or an emoji picker left open goes with its note.
        editor.closePanel()
        editor.onEscape = nil
        editor.outerUndo = nil
        // Nothing the editor says from now on is the map's.
        sheet.controller = nil
        // The steps are settled before the keyboard is given back: taking
        // it can make the host read in another window's map.
        var removed = false
        if writing {
            if held {
                removed = settleHeldTopic(id)
            } else if let before, document.topics[id] != nil, document.topics[id]?.note != start {
                recordStep(before)
            }
        }
        if hadKeyboard, let window = canvas.window, window.firstResponder !== canvas {
            window.makeFirstResponder(canvas)
        }
        sheet.removeFromSuperview()
        // The sheet can be closed from inside its own editor, by Escape or
        // by Undo handed on to the map: it is let go of only once that call
        // has returned.
        DispatchQueue.main.async { _ = sheet }
        return removed
    }

    // MARK: The keyboard going elsewhere

    /// A click anywhere else closes the note: on the map, in the sidebar, in
    /// another pane. That is seen by where the keyboard comes to rest in the
    /// sheet's window. The window losing its key status moves no keyboard
    /// and closes nothing, so another app, or a panel in a window of its
    /// own, leaves the note open.
    private func watchKeyboard(for sheet: TopicNoteSheet) {
        guard let window = sheet.window else { return }
        noteKeyboardWatch = window.observe(\.firstResponder, options: []) { [weak self, weak sheet] _, _ in
            // Asked one turn later, against where the keyboard is then: the
            // editor swaps its own text views as blocks change, and the
            // window itself holds the keyboard for an instant between them.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let sheet, self.noteSheet === sheet else { return }
                    self.keyboardMoved(from: sheet)
                }
            }
        }
    }

    /// Close the note if the keyboard has settled outside it, and leave the
    /// keyboard where it went. The canvas taking it is a press on the map,
    /// which has closed the note already, so this finds nothing to do.
    private func keyboardMoved(from sheet: TopicNoteSheet) {
        guard let window = sheet.window, !isNoteOwn(window.firstResponder, sheet: sheet) else { return }
        closeNote()
    }

    /// The sheet and what is in it, and what the floating layer shows for
    /// it: the editor's slash menu and any field it puts there, whose field
    /// editor is inside the field. A responder that is no view, such as the
    /// window, is not.
    func isNoteOwn(_ responder: NSResponder?, sheet: TopicNoteSheet) -> Bool {
        guard let view = responder as? NSView else { return false }
        return view.isDescendant(of: sheet) || (view !== floatingView && view.isDescendant(of: floatingView))
    }

    // MARK: What is typed

    /// The note's editor changed: put what it holds in the map, with no
    /// step, and tell the host, as a title's keystroke does.
    func noteTyped(_ id: String, blocks: [JSONValue]) {
        guard noteSheet?.topicID == id, isEditable, let old = document.topics[id]?.note, old != blocks else { return }
        // What an input method is composing has changed, if it was that.
        noteCompositionWasKept = false
        // A letter typed in a note is something done to the map: every
        // other view hands over first. Their map read in here finds this
        // letter on its way, and keeps it; it may also close the sheet,
        // when the note's topic has gone from theirs.
        othersHandOver()
        guard noteSheet?.topicID == id, document.topics[id] != nil else { return }
        changeWithoutStep { $0.update([id]) { $0.note = blocks } }
    }

    /// The note's editor took the keyboard: the map is about to be worked
    /// on, as when the canvas takes it.
    func noteDidFocus() {
        othersHandOver()
        host?.mindMapDidFocus(self)
    }

    /// Undo has something to do while a note is open: the note's own
    /// typing; a topic just made with nothing, which closing takes away; a
    /// note changed since it opened, which closing makes a step; or a step
    /// of the map's.
    var noteCanUndo: Bool {
        guard let sheet = noteSheet else { return false }
        if sheet.editor.canUndo || canUndo { return true }
        let id = sheet.topicID
        if noteTopic == id { return document.topics[id]?.hasNothing == true }
        return noteBefore != nil && document.topics[id] != nil && document.topics[id]?.note != noteStart
    }

    // MARK: Another window's map

    /// Whether the sheet holds something this view's own map does not yet
    /// hold: a keystroke on its way into the map. Asked before another
    /// view's map takes the place of this one's.
    var isNoteOnItsWay: Bool {
        guard let sheet = noteSheet, let held = sheet.shown, let own = document.topics[sheet.topicID]?.note else { return false }
        return held != own
    }

    /// Whether an input method is composing in the note's text.
    private func isComposing(in sheet: TopicNoteSheet) -> Bool {
        guard let text = canvas.window?.firstResponder as? NSTextView, text.isDescendant(of: sheet) else { return false }
        return text.hasMarkedText()
    }

    /// Another view's map was read in while a note is open. A topic that
    /// has gone closes it, writing nothing. Otherwise it stays, and their
    /// note, which is the later one, is shown, by the rule a title being
    /// typed has (`typingWasRefreshed`): only a keystroke `onItsWay`, in
    /// the sheet and not yet in this view's map when theirs was read, is
    /// kept over it, and so, once, is what an input method is composing.
    func noteWasRefreshed(onItsWay: Bool) {
        guard let sheet = noteSheet else { return }
        let id = sheet.topicID
        // The steps were forgotten: a topic held for its note is no longer
        // the last step.
        noteTopic = nil
        guard let theirs = document.topics[id]?.note else {
            dropNote()
            return
        }
        noteBefore = document
        noteStart = theirs
        let held = sheet.shown ?? []
        if held != theirs {
            let composing = isComposing(in: sheet)
            if isEditable, onItsWay || (composing && !noteCompositionWasKept) {
                if !onItsWay { noteCompositionWasKept = true }
                changeWithoutStep { $0.update([id]) { $0.note = held } }
            } else {
                noteCompositionWasKept = false
                let hadKeyboard = (canvas.window?.firstResponder as? NSView)?.isDescendant(of: sheet) == true
                // A composition that gives way is given up: the input
                // method is told so before the text goes from under it.
                if composing { (canvas.window?.firstResponder as? NSTextView)?.inputContext?.discardMarkedText() }
                // Loading it forgets the editor's own undo, which would
                // undo to text that is no longer anyone's.
                sheet.show(blocks: theirs)
                if hadKeyboard { caretAtEnd(of: sheet.editor) }
            }
        }
        // Folded away elsewhere: out of the map, and out of sight.
        guard noteSheet === sheet else { return }
        if layout.frames[id] == nil {
            closeNote()
        } else if !selection.contains(id) {
            select([id])
        }
    }

    // MARK: Where the sheet is

    /// Under its topic, or above it when it would pass the bottom of the
    /// pane, inside the pane from side to side, at its own size whatever
    /// the zoom. With room for it on neither side, it goes on the side with
    /// more and is cut to that room, scrolling inside, so that it never
    /// covers its topic or passes the edge of the pane. Cheap, and nothing
    /// is done when nothing changed: it is called at every scroll, which
    /// can come twice for one resize.
    func placeNoteSheet() {
        guard let sheet = noteSheet, let frame = layout.frames[sheet.topicID] else { return }
        let anchor = canvas.convert(frame, to: floatingView)
        // What the pane shows of the map, without its scrollers.
        let room = floatingView.convert(scrollView.contentView.frame, from: scrollView)
        let gap = Self.noteSheetGap
        let below = room.maxY - (anchor.maxY + gap)
        let above = anchor.minY - gap - room.minY
        var height = sheet.fittingHeight
        let goesBelow = height <= below || (height > above && below >= above)
        height = max(min(height, goesBelow ? below : above), TopicNoteSheet.shortest)
        let x = min(max(anchor.minX, room.minX + 8), max(room.maxX - TopicNoteSheet.width - 8, room.minX))
        let y = goesBelow ? anchor.maxY + gap : anchor.minY - gap - height
        let wanted = NSRect(x: x.rounded(), y: y.rounded(), width: TopicNoteSheet.width, height: height.rounded())
        if sheet.frame != wanted { sheet.frame = wanted }
    }

    /// The note's text grew or shrank.
    func noteSheetHeightChanged() {
        placeNoteSheet()
    }

    /// What is in view moved: the sheet goes with its topic, and closes
    /// when the topic has gone out of sight. That is asked once the move in
    /// hand is over: a zoom, and the canvas given more room, pass through
    /// places on their way where the topic is not in view, and a layout
    /// can scroll in the middle of its work.
    func noteFollowsScroll() {
        guard noteSheet != nil else { return }
        placeNoteSheet()
        guard !isNoteSightCheckDue, !isNoteTopicInSight else { return }
        isNoteSightCheckDue = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isNoteSightCheckDue = false
            closeNoteIfOutOfSight()
        }
    }

    /// Close the note open if its topic cannot be seen, or is not on the
    /// map as it is shown.
    func closeNoteIfOutOfSight() {
        guard noteSheet != nil, !isNoteTopicInSight else { return }
        closeNote()
    }

    private var isNoteTopicInSight: Bool {
        guard let id = noteSheet?.topicID, let frame = layout.frames[id] else { return false }
        return frame.intersects(visibleMap)
    }

    /// Whether a command leaves an open note open: the zooms, which only
    /// change the view; Undo and Redo, which undo the note's own typing
    /// first; and Note for the topic whose note it is, which does nothing.
    func keepsNoteOpen(_ command: MapCommand) -> Bool {
        guard let sheet = noteSheet else { return true }
        switch command {
        case .zoomIn, .zoomOut, .actualSize, .zoomToFit, .undo, .redo:
            return true
        case .note:
            return selectedTopic == sheet.topicID
        default:
            return false
        }
    }
}
