import AppKit

/// Something a board is asked to do: by a key, by the Edit menu, by the
/// bar, or by the menu bar.
enum BoardCommand: Equatable, Sendable {
    case delete, selectAll, duplicate, copy, cut, paste
    case group, ungroup, bringToFront, sendToBack
    /// A colour for what is selected and for what is made next. `nil` takes
    /// a card's colour away.
    case color(BoardColor?)
    /// Which ends of the arrows selected have a head.
    case heads(BoardHeads)
    case tool(BoardTool)
    case undo, redo
    case zoomIn, zoomOut, actualSize, zoomToFit
    case exportPDF, exportPNG
}

// What the keyboard does on a board, while no card is being typed in, and
// the commands the keys and the menus share.
extension WhiteboardController {
    static let pasteboardType = NSPasteboard.PasteboardType("com.heracles.notes.board")
    /// How far down and right of its original a copy lands.
    static let copyOffset: CGFloat = 16

    // MARK: Keys

    /// A key pressed with the canvas holding the keyboard. False when the
    /// key is not the board's, and goes on to whoever is next.
    func keyDown(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let plain = modifiers.subtracting(.shift).isEmpty
        switch event.keyCode {
        case 51, 117 where plain:  // Delete, Forward Delete
            perform(.delete)
            return true
        case 123, 124, 125, 126 where plain:  // Left, Right, Down, Up
            guard isEditable, !selection.isEmpty else { return false }
            let step: CGFloat = modifiers.contains(.shift) ? 10 : 1
            let by: CGSize
            switch event.keyCode {
            case 123: by = CGSize(width: -step, height: 0)
            case 124: by = CGSize(width: step, height: 0)
            case 125: by = CGSize(width: 0, height: step)
            default: by = CGSize(width: 0, height: -step)
            }
            nudge(by: by)
            return true
        case 36, 76 where modifiers.isEmpty:  // Return, Enter: into the one card selected
            guard isEditable, selection.count == 1, let id = selection.first, document.item(id)?.kind.isCard == true else { return false }
            beginEditing(id)
            return true
        case 53 where modifiers.isEmpty:  // Escape: put the tool down, then let go of what is selected
            if tool != .select {
                tool = .select
            } else {
                select([])
            }
            return true
        default:
            break
        }
        // A bare letter is a tool, and a bracket puts things in front or behind.
        guard modifiers.isEmpty, let letter = event.charactersIgnoringModifiers?.lowercased() else { return false }
        let tools: [String: BoardTool] = [
            "v": .select, "c": .card, "s": .sticky, "r": .shape(.rectangle), "o": .shape(.ellipse), "d": .shape(.diamond),
            "a": .arrow, "p": .pen,
        ]
        if let chosen = tools[letter] {
            perform(.tool(chosen))
            return true
        }
        switch letter {
        case "]": perform(.bringToFront)
        case "[": perform(.sendToBack)
        default: return false
        }
        return true
    }

    /// Move what is selected by a little. Presses one after another are
    /// one step to undo.
    private func nudge(by offset: CGSize) {
        let moving = selection
        if !isNudging {
            beginStep()
            isNudging = true
        }
        var changed = document
        changed.move(moving, by: offset)
        // Not through `change`, which would end the run of presses.
        setWithinStep(changed)
    }

    // MARK: Commands

    func canPerform(_ command: BoardCommand) -> Bool {
        let hasSelection = !selection.isEmpty
        switch command {
        case .copy:
            return hasSelection
        case .selectAll:
            return document.items.contains { !$0.kind.isUnknown }
        case .zoomIn, .zoomOut, .actualSize, .zoomToFit:
            return true
        case .exportPDF, .exportPNG:
            return document.bounds(layout) != nil
        default:
            break
        }
        // Everything else changes the board.
        guard isEditable else { return false }
        switch command {
        case .delete, .duplicate, .cut, .bringToFront, .sendToBack:
            return hasSelection
        case .color(let chosen):
            // A colour is also for what is made next, so one is chosen
            // with nothing selected. No colour is for a card that is there.
            return chosen != nil || hasSelection
        case .heads:
            return document.items.contains { selection.contains($0.id) && $0.kind.isArrow }
        case .group:
            let groups = Set(document.items.filter { selection.contains($0.id) }.map(\.group))
            // More than one thing, and not one group already.
            return selection.count > 1 && !(groups.count == 1 && groups.first != .some(nil))
        case .ungroup:
            return document.items.contains { selection.contains($0.id) && $0.group != nil }
        case .paste:
            return canPaste(from: pasteboard)
        case .tool:
            return true
        case .undo:
            return canUndo
        case .redo:
            return canRedo
        default:
            return false
        }
    }

    func perform(_ command: BoardCommand) {
        guard canPerform(command) else { return }
        switch command {
        case .delete:
            let doomed = selection
            change { $0.remove(doomed, self.layout) }
        case .selectAll:
            select(Set(document.items.filter { !$0.kind.isUnknown }.map(\.id)))
        case .duplicate:
            pasteCopy(document.copied(selection, layout), by: CGSize(width: Self.copyOffset, height: Self.copyOffset))
        case .copy:
            copySelection()
        case .cut:
            copySelection()
            let doomed = selection
            change { $0.remove(doomed, self.layout) }
        case .paste:
            paste(from: pasteboard)
        case .group:
            let members = selection
            let name = newID()
            change { $0.group(members, as: name) }
            select(members)
        case .ungroup:
            let members = selection
            change { $0.ungroup(members) }
        case .bringToFront:
            let moved = selection
            change { $0.bringToFront(moved) }
        case .sendToBack:
            let moved = selection
            change { $0.sendToBack(moved) }
        case .color(let chosen):
            let coloured = selection
            guard !coloured.isEmpty else {
                // Nothing is selected: the colour is for what the tool in
                // hand makes next, and nothing on the board is changed.
                if let chosen {
                    if tool == .sticky { stickyColor = chosen } else { color = chosen }
                }
                return
            }
            let kinds = document.items.filter { coloured.contains($0.id) }.map(\.kind)
            // What is made next takes the colour too: stickies one, and
            // everything else another.
            if let chosen {
                if kinds.contains(where: \.isCard) { stickyColor = chosen }
                if kinds.contains(where: { !$0.isCard }) { color = chosen }
            }
            change { $0.setColor(chosen, of: coloured) }
        case .heads(let chosen):
            let arrows = selection
            change { $0.setHeads(chosen, of: arrows) }
        case .tool(let chosen):
            tool = chosen
        case .undo:
            undo()
        case .redo:
            redo()
        case .zoomIn:
            zoomIn()
        case .zoomOut:
            zoomOut()
        case .actualSize:
            actualSize()
        case .zoomToFit:
            zoomToFit()
        case .exportPDF, .exportPNG:
            // The app around the board asks where to, and writes the file.
            break
        }
    }

    // MARK: Copy and paste

    private func copySelection() {
        let copy = document.copied(selection, layout)
        guard !copy.items.isEmpty else { return }
        pasteboard.clearContents()
        pasteboard.setString(copy.json, forType: Self.pasteboardType)
        // To anything else, a copy of cards is their words.
        let words = copy.items.compactMap { item -> String? in
            guard case .card(_, _, let blocks) = item.kind else { return nil }
            let text = BoardDocument.plainText(of: blocks)
            return text.isEmpty ? nil : text
        }
        if !words.isEmpty { pasteboard.setString(words.joined(separator: "\n\n"), forType: .string) }
        // And to a page, or to another card's text, the blocks they hold.
        let blocks = copy.items.flatMap { item -> [JSONValue] in
            guard case .card(_, _, let blocks) = item.kind else { return [] }
            return blocks
        }
        if !blocks.isEmpty { pasteboard.setString(BoardDocument.cardDocument(blocks), forType: BlockEditorController.pasteboardType) }
        // The first paste of this copy is the first.
        pasteCount = 0
        pasteChange = pasteboard.changeCount
    }

    /// Whether the clipboard holds anything a board takes: things copied
    /// from a board, or text or a picture from anywhere, which becomes a
    /// card.
    func canPaste(from pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: [Self.pasteboardType, BlockEditorController.pasteboardType, .string, .html, .rtf, .png, .tiff]) != nil
            || !BlockEditorController.imageFiles(on: pasteboard).isEmpty
    }

    private func paste(from pasteboard: NSPasteboard) {
        guard let text = pasteboard.string(forType: Self.pasteboardType) else {
            pasteFromElsewhere(pasteboard)
            return
        }
        guard let copy = BoardDocument(json: text, newID: newID), !copy.items.isEmpty else { return }
        if pasteChange != pasteboard.changeCount {
            pasteChange = pasteboard.changeCount
            pasteCount = 0
        }
        pasteCount += 1
        // Beside what it was copied from when that is on this board, each
        // paste a little further on. On another board, in the middle of
        // what is in view.
        let isFromHere = copy.items.contains { document.item($0.id) != nil }
        var offset = CGSize(width: Self.copyOffset * CGFloat(pasteCount), height: Self.copyOffset * CGFloat(pasteCount))
        if !isFromHere, let bounds = copy.bounds(BoardLayout()) {
            let visible = visibleBoard
            offset = CGSize(width: (visible.midX - bounds.midX).rounded(), height: (visible.midY - bounds.midY).rounded())
        }
        pasteCopy(copy, by: offset)
    }

    private func pasteCopy(_ copy: BoardDocument, by offset: CGSize) {
        guard !copy.items.isEmpty else { return }
        var pasted: Set<String> = []
        change { pasted = $0.paste(copy, by: offset, newID: self.newID) }
        select(pasted)
    }
}
