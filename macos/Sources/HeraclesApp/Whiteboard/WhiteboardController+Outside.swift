import AppKit

// What comes onto a board from outside it: a note dragged from the sidebar,
// a picture file dragged from the Finder, and text or a picture pasted from
// anywhere else.
extension WhiteboardController {
    private static let linkSize = CGSize(width: BoardDocument.linkWidth, height: BoardLayout.linkHeight)

    /// A note let go on the board becomes a link to it, with its middle
    /// where it was let go. False when it is not taken.
    @discardableResult
    func drop(noteID dropped: String, at point: CGPoint) -> Bool {
        // A board is not linked to from itself.
        guard isEditable, !dropped.isEmpty, dropped != noteID else { return false }
        let id = newID()
        let origin = CGPoint(x: (point.x - Self.linkSize.width / 2).rounded(), y: (point.y - Self.linkSize.height / 2).rounded())
        change { $0.add(BoardItem(id: id, kind: .link(origin: origin, width: Self.linkSize.width, noteID: dropped))) }
        select([id])
        return true
    }

    /// Picture files let go on the board become cards, each holding its
    /// picture. False when none of them is a picture.
    @discardableResult
    func drop(pictures files: [URL], at point: CGPoint) -> Bool {
        guard isEditable else { return false }
        let blocks = imageBlocks(BlockEditorController.images(in: files))
        guard !blocks.isEmpty else { return false }
        var made: Set<String> = []
        change { board in
            for (index, block) in blocks.enumerated() {
                let id = self.newID()
                // Each a little down and right of the one before.
                let shift = CGFloat(index) * Self.copyOffset
                let frame = CGRect(x: point.x + shift, y: point.y + shift, width: Self.cardWidth, height: 0)
                board.add(BoardItem(id: id, kind: .card(frame: frame, color: nil, blocks: [block])))
                made.insert(id)
            }
        }
        select(made)
        return true
    }

    /// Pictures as image blocks, each kept by the app first: a card holds
    /// the address the app gives, never a file's path.
    private func imageBlocks(_ images: [(data: Data, mime: String, name: String?)]) -> [JSONValue] {
        images.compactMap { image in
            guard let source = host?.editorHost?.editor(askingEditor, storeImage: image.data, mime: image.mime) else { return nil }
            return .object([
                "type": .string("image"),
                "attrs": .object(["src": .string(source), "alt": image.name.map(JSONValue.string) ?? .null, "title": .null]),
            ])
        }
    }

    /// Text or a picture from anywhere else becomes a new card holding it,
    /// in the middle of what is in view.
    func pasteFromElsewhere(_ pasteboard: NSPasteboard) {
        guard isEditable else { return }
        var blocks: [JSONValue] = []
        // Blocks copied in a page, or in a card's text: the blocks they are.
        if let own = pasteboard.string(forType: BlockEditorController.pasteboardType) {
            blocks = BoardDocument.blocks(ofCardDocument: own)
        }
        let hasText = pasteboard.availableType(from: [.string, .html, .rtf]) != nil
        if blocks.isEmpty, !hasText || !BlockEditorController.imageFiles(on: pasteboard).isEmpty {
            // A picture, or picture files copied in the Finder.
            blocks = imageBlocks(BlockEditorController.images(on: pasteboard))
        }
        if blocks.isEmpty, let html = BlockEditorController.html(on: pasteboard),
            let converted = host?.editorHost?.editor(askingEditor, documentFromHTML: html)
        {
            // Converted by the app, by the rules it has for a page.
            blocks = BoardDocument.blocks(ofCardDocument: converted)
        }
        if blocks.isEmpty, let string = pasteboard.string(forType: .string) {
            // A paragraph for each line that has words.
            blocks = string.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .map { line in
                    .object(["type": .string("paragraph"), "content": .array([.object(["type": .string("text"), "text": .string(line)])])])
                }
        }
        guard !blocks.isEmpty else { return }
        let visible = visibleBoard
        let id = newID()
        let frame = CGRect(
            x: (visible.midX - Self.cardWidth / 2).rounded(), y: (visible.midY - 40).rounded(), width: Self.cardWidth, height: 0)
        change { $0.add(BoardItem(id: id, kind: .card(frame: frame, color: nil, blocks: blocks))) }
        select([id])
    }

    // MARK: Drags over the canvas

    /// What a drag carrying this may do on the board: nothing, or leave a
    /// copy, which is what a link to a note and a card of a picture are.
    func dragOperation(for pasteboard: NSPasteboard) -> NSDragOperation {
        guard isEditable else { return [] }
        if let dropped = pasteboard.string(forType: .sidebarNote) { return dropped == noteID || dropped.isEmpty ? [] : .copy }
        return BlockEditorController.imageFiles(on: pasteboard).isEmpty ? [] : .copy
    }

    func takeDrop(from pasteboard: NSPasteboard, at point: CGPoint) -> Bool {
        // A drop changes a board that may not have the keyboard.
        host?.whiteboardWillBeUsed(self)
        if let dropped = pasteboard.string(forType: .sidebarNote) { return drop(noteID: dropped, at: point) }
        return drop(pictures: BlockEditorController.imageFiles(on: pasteboard), at: point)
    }
}
