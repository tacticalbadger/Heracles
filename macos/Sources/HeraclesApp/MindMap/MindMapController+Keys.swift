import AppKit

// What the keyboard does on a map while no title has the caret, and the
// commands the keys, the menus and the bar share.
extension MindMapController {
    // MARK: Keys

    /// A key pressed with the canvas holding the keyboard. False when the
    /// key is not the map's, and goes on to whoever is next.
    func keyDown(_ event: NSEvent) -> Bool {
        // A key is something done on the map: every other view hands over
        // what it holds before the key finds what is selected.
        othersHandOver()
        // A key on the canvas settles a note or a panel still open, whatever it does.
        let aimed = selection
        closeNote()
        settlePanel()
        // A key pressed for a topic that settling took away is not pressed
        // for the topic before it.
        if hasGone(aimed) { return true }
        // With the caret in a title every key is the text view's.
        guard typing == nil else { return false }
        // The menu opened with `/` takes the keys it knows first.
        if menu != nil, handleMenuKey(event) { return true }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        // Held down, the keys that make a topic would make one at every
        // repeat: a topic is made for each press.
        if event.isARepeat, [36, 48, 76].contains(event.keyCode) { return true }
        // The outline's own keys: the arrows go by rows and fold, and Tab
        // moves a row in and out.
        if let used = outlineKey(event, modifiers: modifiers) { return used }
        switch (event.keyCode, modifiers) {
        case (48, []):  // Tab
            return performIfPossible(.addChild)
        case (36, []), (76, []):  // Return, Enter
            return performIfPossible(.addSibling)
        case (36, [.shift]), (76, [.shift]):
            return performIfPossible(.addSiblingAbove)
        case (36, [.command]), (76, [.command]):
            return performIfPossible(.editTitle)
        case (51, []), (117, []):  // Delete, Forward Delete
            return performIfPossible(.delete)
        case (53, []):  // Escape
            select([])
            return true
        case (123, []), (124, []), (125, []), (126, []):  // Left, Right, Down, Up
            goToNearest(toward: [123: .left, 124: .right, 125: .down, 126: .up][event.keyCode] ?? .right)
            return true
        case (126, [.option]):
            return performIfPossible(.moveUp)
        case (125, [.option]):
            return performIfPossible(.moveDown)
        case (49, []), (49, [.shift]):  // Space, held: a drag moves the canvas
            isSpaceDown = true
            return true
        case (49, _):
            // Space with Option or another key is no character a title
            // begins with: Option-Space is a no-break space.
            return false
        default:
            break
        }
        if modifiers == [.command], event.charactersIgnoringModifiers?.lowercased() == "a" {
            perform(.selectAll)
            return true
        }
        if modifiers == [.command], event.charactersIgnoringModifiers == "/" {
            return performIfPossible(.fold)
        }
        // A key that types begins a new title in place of the old.
        guard modifiers.isDisjoint(with: [.command, .control]), let characters = event.characters,
            let first = characters.unicodeScalars.first, Self.isTyped(first)
        else { return false }
        // A slash opens the menu for what is selected, and begins no title.
        if characters == "/" {
            guard isEditable, !selection.isEmpty else { return false }
            openMenu()
            return true
        }
        guard isEditable, selection.count == 1, let id = selection.first, titleRect(of: id) != nil else { return false }
        beginTyping(id, replacingWith: characters)
        return true
    }

    /// A character that is typed: not a control character and not one of
    /// the codes the keyboard gives its function and arrow keys.
    static func isTyped(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return value >= 0x20 && value != 0x7F && !(0xF700...0xF8FF).contains(value)
    }

    private func performIfPossible(_ command: MapCommand) -> Bool {
        guard canPerform(command) else { return false }
        perform(command)
        return true
    }

    /// An arrow key: the nearest topic that way from the one selected, or
    /// the centre with none.
    private func goToNearest(toward way: MapGrowth) {
        guard let from = layout.order.first(where: selection.contains) else {
            // The root shown: the centre, or a branch shown alone.
            let start = branch ?? document.rootID
            if layout.frames[start] != nil { select([start]) }
            return
        }
        guard let next = layout.nearest(from: from, toward: way) else { return }
        select([next])
        if let frame = layout.frames[next] { viewport.show(frame) }
    }

    // MARK: Commands

    /// The one topic selected, and nothing else.
    var selectedTopic: String? {
        guard selection.count == 1, let id = selection.first, document.topics[id] != nil else { return nil }
        return id
    }

    /// The topic whose shape the Shape menu sets: the one topic selected,
    /// or the centre with nothing selected. `nil` with more than one, or
    /// with something that is not a topic.
    var shapeTarget: String? {
        if selection.isEmpty { return document.rootID }
        return selectedTopic
    }

    /// The shape the Shape menu ticks: the map's for the centre, and a
    /// branch's own, `nil` for one that takes the map's.
    var currentShape: MapStructure? {
        guard let id = shapeTarget else { return nil }
        return id == document.rootID ? document.structure(of: id) : document.topics[id]?.structure
    }

    var selectedTopics: [String] {
        layout.order.filter(selection.contains)
    }

    func canPerform(_ command: MapCommand) -> Bool {
        switch command {
        case .selectAll, .find:
            return true
        case .zoomIn, .zoomOut, .actualSize, .zoomToFit:
            // The outline is always at its true size.
            return !isOutline
        case .outline(let on):
            return on != isOutline
        case .showBranchOnly:
            guard let id = selectedTopic else { return false }
            return id != document.rootID && id != branch
        case .showWholeMap:
            return branch != nil
        case .copy:
            // A map that cannot be changed is still copied from.
            return !copiedTopics.isEmpty
        case .exportPDF, .exportPNG, .exportOPML:
            // A map always has its centre to write out, and one in the
            // trash is written out as a whiteboard in the trash is.
            return true
        case .note:
            // A note that is not empty is read on a map that cannot be changed.
            guard let id = selectedTopic else { return false }
            return isEditable || document.topics[id]?.note.isEmpty == false
        default:
            break
        }
        guard isEditable else { return false }
        switch command {
        case .addChild:
            return selectedTopic != nil
        case .addSibling, .addSiblingAbove:
            // Nothing is added beside a branch shown alone, where it could
            // not be seen.
            guard let id = selectedTopic, id != branch else { return false }
            return document.topics[id]?.summary == nil
        case .addParent:
            guard let id = selectedTopic, id != branch else { return false }
            return id != document.rootID && document.topics[id]?.summary == nil
        case .editTitle:
            return selection.count == 1
        case .delete:
            // Delete with the caret in a title is the text view's.
            return typing == nil && !selection.isEmpty && selection != [document.rootID]
        case .deleteTopicOnly:
            return selection.contains { $0 != document.rootID && document.topics[$0] != nil }
        case .moveUp, .moveDown:
            // The root shown stays where it is, as the centre does.
            guard let id = selectedTopic, id != branch else { return false }
            let run = document.run(of: id)
            guard let at = run.firstIndex(of: id) else { return false }
            return command == .moveUp ? at > 0 : at < run.count - 1
        case .fold:
            return selection.contains(where: canFold)
        case .foldAll, .unfoldAll:
            return true
        case .undo:
            return canUndoNow
        case .redo:
            return canRedoNow
        case .look:
            return true
        case .shape(let shape):
            // A branch's own shape is taken away; the map always has one.
            guard let id = shapeTarget else { return false }
            return shape != nil || id != document.rootID
        case .color, .checkbox, .marker, .label:
            return selection.contains { document.topics[$0] != nil }
        case .link, .picture:
            return selectedTopic != nil
        case .relationship:
            // With two topics selected it joins them; otherwise the pointer draws it.
            return true
        case .boundary, .summary:
            let topics = Set(selectedTopics.filter { document.topics[$0] != nil })
            return !topics.isEmpty && document.canGroup(topics)
        case .cut:
            return !copiedTopics.isEmpty
        case .duplicate:
            // A copy of the root shown would land beside it, out of sight.
            return !copiedTopics.isEmpty && !(branch.map(selection.contains) ?? false)
        case .paste:
            return canPaste(from: pasteboard)
        default:
            return false
        }
    }

    /// A topic with something under it, other than the centre.
    private func canFold(_ id: String) -> Bool {
        id != document.rootID && !(document.childOrder[id] ?? []).isEmpty
    }

    /// Whether settling what was open took away something that was
    /// selected: a topic just made and given nothing, which goes when its
    /// note, its panel or its typing is settled.
    func hasGone(_ aimed: Set<String>) -> Bool {
        aimed.contains { !isInDocument($0) }
    }

    /// Whether a command acts on what is selected. The rest are the view's
    /// and the whole map's: the zooms, the outline, Find, the look, Fold
    /// All and Unfold All, Select All, Show Whole Map, Undo and Redo, and
    /// the exports. A shape is the selected topic's whenever anything is
    /// selected.
    func actsOnSelection(_ command: MapCommand) -> Bool {
        switch command {
        case .zoomIn, .zoomOut, .actualSize, .zoomToFit, .outline, .find, .look, .foldAll, .unfoldAll, .selectAll,
             .showWholeMap, .undo, .redo, .exportPDF, .exportPNG, .exportOPML:
            return false
        default:
            return true
        }
    }

    func perform(_ command: MapCommand) {
        // Whatever the route, a key, the bar, a menu, every other view of
        // the map hands over what it holds before this one is changed: a
        // button in a bar does not take the keyboard, so nothing else says
        // so. It costs nothing when no other view holds anything.
        othersHandOver()
        // A command from anywhere but the menu itself closes it: what it
        // listed was for the map as it was. The menu closes before it
        // performs what was chosen.
        closeMenu()
        // What the command is aimed at: what is selected as it is chosen.
        let aimed = selection
        // A note or a panel open is settled before the command finds its
        // target: a topic held for either with nothing in it is not one.
        if !keepsNoteOpen(command) { closeNote() }
        settlePanel()
        // A topic just made and given nothing goes when what held it is
        // settled, and the topic before it is selected. A command aimed at
        // the topic that has gone does nothing more: it is not aimed at
        // the one before it.
        if actsOnSelection(command), hasGone(aimed) { return }
        guard canPerform(command) else { return }
        // A topic just made and given nothing, kept for its note.
        var held: String?
        switch command {
        case .zoomIn, .zoomOut, .actualSize, .zoomToFit, .outline:
            // The view only, which a title being typed stays through: in
            // the outline the caret stays on its row.
            break
        case .editTitle:
            break
        case .undo, .redo:
            // With the caret in a title, the title's own history first:
            // the same whatever the route.
            break
        case .look, .shape, .color, .checkbox:
            // Chosen while a title has the caret, the typing goes on:
            // `change` makes what was typed a step of its own first.
            break
        case .marker, .label, .link, .picture:
            // The panel takes the keyboard, which ends the typing. A topic
            // just made with nothing in it lives while its panel is open,
            // and goes if the panel gives it nothing.
            closePanel()
            if !holdNewTopicForPanel() { endTyping() }
        case .note:
            // The sheet takes the keyboard, which ends the typing. A topic
            // just made with nothing in it lives while its note is open, and
            // goes if the note is left empty.
            held = holdNewTopic()
            if held == nil { endTyping() }
        default:
            // Everything else is done to the map with no caret in it.
            finishTyping(removingEmptyNew: true)
        }
        // Ending the typing takes away a topic just made and left empty,
        // by the same rule: no panel is opened and nothing is deleted,
        // folded, copied or put round the topic before it in its place.
        if actsOnSelection(command), hasGone(aimed) { return }
        guard canPerform(command) else {
            if let held { settleHeldTopic(held) }
            return
        }
        switch command {
        case .addChild:
            guard let id = selectedTopic else { return }
            addTopic { $0.addChild(of: id, newID: self.newID) }
        case .addSibling:
            guard let id = selectedTopic else { return }
            addTopic { $0.addSibling(of: id, newID: self.newID) }
        case .addSiblingAbove:
            guard let id = selectedTopic else { return }
            addTopic { $0.addSibling(of: id, above: true, newID: self.newID) }
        case .addParent:
            guard let id = selectedTopic else { return }
            addTopic { $0.addParent(of: id, newID: self.newID) }
        case .editTitle:
            guard let id = selection.first else { return }
            beginTyping(id)
        case .delete:
            deleteSelection { $0.remove($1) }
        case .deleteTopicOnly:
            deleteSelection { $0.removeKeepingChildren($1) }
        case .selectAll:
            select(Set(layout.order))
        case .undo:
            undo()
        case .redo:
            redo()
        case .moveUp, .moveDown:
            guard let id = selectedTopic else { return }
            change { $0.shift(id, by: command == .moveUp ? -1 : 1) }
            if let frame = layout.frames[id] { viewport.show(frame) }
        case .fold:
            let foldable = Set(selection.filter(canFold))
            // Folded if any was open, and opened only when all were folded.
            let folding = foldable.contains { document.topics[$0]?.folded == false }
            change { $0.setFolded(foldable, folding) }
        case .foldAll:
            change { $0.foldAll() }
        case .unfoldAll:
            change { $0.unfoldAll() }
        case .look(let look):
            change { $0.look = look }
        case .shape(let shape):
            guard let id = shapeTarget else { return }
            change { $0.update([id]) { $0.structure = shape } }
        case .color(let color):
            let topics = Set(selection.filter { document.topics[$0] != nil })
            change { $0.update(topics) { $0.color = color } }
        case .checkbox, .marker, .label, .link, .picture, .relationship, .boundary, .summary:
            performCarried(command)
        case .note:
            guard let id = selectedTopic else { return }
            openNote(of: id, holding: held == id)
        case .copy:
            copySelection()
        case .cut:
            copySelection()
            deleteSelection { $0.remove($1) }
        case .paste:
            paste(from: pasteboard)
        case .duplicate:
            duplicateSelection()
        case .zoomIn:
            viewport.zoomIn()
        case .zoomOut:
            viewport.zoomOut()
        case .actualSize:
            viewport.actualSize()
        case .zoomToFit:
            viewport.zoomToFit()
        case .outline(let on):
            setOutline(on)
        case .find:
            beginFinding()
        case .showBranchOnly:
            guard let id = selectedTopic else { return }
            showBranch(id)
        case .showWholeMap:
            showWholeMap()
        case .exportPDF, .exportPNG, .exportOPML:
            // The app around the map asks where to, and writes the file:
            // `Workspace.sendToMap` takes these before they come here.
            break
        }
    }

    /// Make a topic by one of the document's edits, select it, bring it
    /// into view and put the caret in it. The topic and the first title
    /// typed into it are one step.
    func addTopic(_ make: (inout MindMapDocument) -> String?) {
        let selected = selection
        beginStep()
        var made: String?
        changeWithinStep { made = make(&$0) }
        guard let id = made, document.topics[id] != nil else {
            forgetStep()
            return
        }
        select([id])
        if let frame = layout.frames[id] { viewport.show(frame) }
        beginTyping(id, isNew: true)
        // A topic that could not be given the caret is one that does not
        // show. It is not left there, empty and unseen, to be saved: the
        // map is put back as it was, with what was selected.
        guard typing != id else { return }
        if !revertStep() {
            changeWithinStep { document in
                // A parent made over a topic leaves that topic where it was.
                if document.childOrder[id]?.isEmpty == false {
                    document.removeKeepingChildren([id])
                } else {
                    document.remove([id])
                }
            }
        }
        select(selected)
    }

    /// Take away what is selected, and select the topic that was before
    /// the first of it in reading order, or that one's parent.
    func deleteSelection(_ remove: (inout MindMapDocument, Set<String>) -> Void) {
        let doomed = selection
        let first = selectedTopics.first { $0 != document.rootID }
        var next: String?
        if let first, let at = layout.order.firstIndex(of: first) {
            next = at > 0 ? layout.order[at - 1] : document.topics[first]?.parent
        }
        change { remove(&$0, doomed) }
        select(next.map { [$0] } ?? [])
    }
}
