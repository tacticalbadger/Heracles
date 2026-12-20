import AppKit

// What goes between a map and the rest of the Mac: Copy, Cut, Paste and
// Duplicate, a note dragged from the sidebar, and a picture file dragged
// from the Finder. Done as the whiteboard does them for its own things.
//
// Everything here changes the map through `change`, as one step, with the
// ids of what it makes worked out before the change: `change` may run its
// work twice, and must make the same map each time.
extension MindMapController {
    /// The map's own kind on the clipboard: a fragment's document.
    static let pasteboardType = NSPasteboard.PasteboardType("com.heracles.notes.mindmap")
    /// How far each paste of the same copy, and a floating topic's
    /// duplicate, lands down and right of the one before.
    static let pasteOffset: CGFloat = 16

    /// The topics Copy, Cut and Duplicate take: those selected, without
    /// the centre, which is the map itself and is never copied as a topic.
    var copiedTopics: Set<String> {
        Set(selection.filter { $0 != document.rootID && document.topics[$0] != nil })
    }

    // MARK: Copy

    /// Put the selected topics on the clipboard three ways: as the map's
    /// own, as a page's blocks, and as an indented list for any other app.
    func copySelection() {
        let topics = copiedTopics
        guard !topics.isEmpty else { return }
        let fragment = document.fragment(of: topics)
        // Neither a page nor plain text can look a note up, so a topic that
        // only stands for one is given the name the map shows for it.
        let named = namingNotes(in: fragment)
        pasteboard.clearContents()
        pasteboard.setString(fragment.json, forType: Self.pasteboardType)
        if let blocks = host?.mindMap(self, blocksOfTopics: named.json) {
            pasteboard.setString(blocks, forType: BlockEditorController.pasteboardType)
        }
        pasteboard.setString(Self.indentedList(of: named), forType: .string)
        // The first paste of this copy is the first.
        floatingPastes = 0
        pastedChange = pasteboard.changeCount
    }

    /// A fragment with each topic that only stands for a note titled with
    /// the note's name, as the canvas draws it.
    private func namingNotes(in fragment: MindMapDocument) -> MindMapDocument {
        var named = fragment
        for (id, topic) in fragment.topics {
            guard let shown = measurer.shownName(of: topic) else { continue }
            named.topics[id]?.title = MindMapDocument.inline(shown.name)
        }
        return named
    }

    /// The topics under a fragment's centre a line each, a tab for each
    /// level below the first, and a checkbox as a list in Markdown has one.
    static func indentedList(of fragment: MindMapDocument) -> String {
        let base = fragment.depth(of: fragment.rootID) + 1
        return fragment.descendants(of: fragment.rootID).map { id in
            var line = String(repeating: "\t", count: max(fragment.depth(of: id) - base, 0))
            switch fragment.topics[id]?.check {
            case .todo: line += "[ ] "
            case .done: line += "[x] "
            case nil: break
            }
            return line + fragment.plainTitle(of: id)
        }.joined(separator: "\n")
    }

    // MARK: Paste

    /// Whether the clipboard holds anything of a kind a map takes: topics
    /// copied on a map, blocks copied in a page, text, a picture, or a
    /// file, which may be one.
    ///
    /// Only the kinds are asked for, never what is in them. The menus ask
    /// this at every change of the map, each keystroke among them, and
    /// reading another app's clipboard when nobody has pasted is what the
    /// Mac warns its owner of. Whether the text is blank, or the file a
    /// picture, is found out by the paste, which then does nothing.
    func canPaste(from pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: [Self.pasteboardType, BlockEditorController.pasteboardType, .string, .png, .tiff, .fileURL]) != nil
    }

    /// The most lines of pasted text read, as an import stops at 20,000
    /// topics: a paste has no other cap, and is made in one change.
    static let longestPastedText = 20_000

    /// Paste as children of the one topic selected; with none or several,
    /// floating, the first in the middle of what is in view, or at `point`
    /// when it is given.
    func paste(from pasteboard: NSPasteboard, at point: CGPoint? = nil) {
        guard isEditable, let fragment = pasted(from: pasteboard),
            let first = fragment.childOrder[fragment.rootID]?.first, let topic = fragment.topics[first]
        else { return }
        let place: MapPlace
        if point == nil, let parent = selectedTopic {
            place = .child(of: parent, at: nil, side: nil)
        } else if let branch {
            // Floating, it would not be seen beside a branch shown alone.
            place = .child(of: branch, at: nil, side: nil)
        } else {
            if pastedChange != pasteboard.changeCount {
                pastedChange = pasteboard.changeCount
                floatingPastes = 0
            }
            // Each paste of the same copy a little further on.
            let shift = point == nil ? CGFloat(floatingPastes) * Self.pasteOffset : 0
            let middle = point ?? CGPoint(x: visibleMap.midX, y: visibleMap.midY)
            let size = measurer.box(of: topic, level: .other, look: document.look).size
            place = .floating(CGPoint(x: (middle.x - size.width / 2 + shift).rounded(),
                                      y: (middle.y - size.height / 2 + shift).rounded()))
        }
        let grafted = graft(fragment, at: place)
        guard !grafted.isEmpty else { return }
        // Only a paste that landed moves the next one on.
        if point == nil, case .floating = place { floatingPastes += 1 }
        select(Set(grafted))
    }

    /// Paste floating at a point: the right-click menu's Paste on empty
    /// canvas. It hands over and settles what is open first, as a command does.
    func paste(at point: CGPoint) {
        prepareForChangeFromOutside()
        guard canPaste(from: pasteboard) else { return }
        paste(from: pasteboard, at: point)
    }

    /// What the clipboard holds, as a fragment whose centre holds the topics
    /// to paste: the first of the map's own, a page's blocks, a picture, and
    /// text. `nil` when none of them gives a topic.
    private func pasted(from pasteboard: NSPasteboard) -> MindMapDocument? {
        func topics(_ json: String?) -> MindMapDocument? {
            guard let json, let fragment = MindMapDocument(json: json),
                fragment.childOrder[fragment.rootID]?.isEmpty == false
            else { return nil }
            return fragment
        }
        if let own = topics(pasteboard.string(forType: Self.pasteboardType)) { return own }
        if let blocks = pasteboard.string(forType: BlockEditorController.pasteboardType),
            let converted = topics(host?.mindMap(self, topicsOfBlocks: blocks))
        {
            return converted
        }
        // A picture, unless what is copied is text that comes with one, as
        // the whiteboard and the page take it; picture files are pictures.
        // Pictures none of which can be taken paste nothing: the text that
        // comes with picture files is only their names.
        let files = BlockEditorController.imageFiles(on: pasteboard)
        if pasteboard.availableType(from: [.string]) == nil || !files.isEmpty {
            let images: [(Data, String)] = files.isEmpty
                ? BlockEditorController.images(on: pasteboard).compactMap { image in
                    image.data.count <= Self.largestPictureFile ? (image.data, image.mime) : nil
                }
                : files.compactMap(Self.pictureFile(at:))
            return pictureTopics(images)
        }
        // Text that is empty or only white space makes no topic.
        guard let text = pasteboard.string(forType: .string), text.contains(where: { !$0.isWhitespace }) else { return nil }
        return topics(host?.mindMap(self, topicsOfText: Self.firstLines(of: text)))
    }

    /// The text's first lines, as many as are read.
    static func firstLines(of text: String) -> String {
        var count = 0
        var end = text.endIndex
        for index in text.indices where text[index].isNewline {
            count += 1
            if count == longestPastedText {
                end = index
                break
            }
        }
        return String(text[..<end])
    }

    // MARK: Duplicate

    /// Put a copy of the selected topics after the last of them, as its
    /// next siblings; a floating topic's copy floats a little down and
    /// right of it. The clipboard is left alone.
    func duplicateSelection() {
        let topics = copiedTopics
        let roots = document.roots(of: topics)
        guard !roots.isEmpty else { return }
        let fragment = document.fragment(of: topics)
        let attached = roots.filter { document.topics[$0]?.parent != nil }
        let place: MapPlace
        if let last = attached.last, let parent = document.topics[last]?.parent {
            // After it, or after the last child for a summary's topic,
            // which has no place among the ordinary children.
            let at = document.children(of: parent).firstIndex(of: last).map { $0 + 1 }
            place = .child(of: parent, at: at, side: document.side(of: last))
        } else {
            place = .floating(shifted(document.topics[roots[0]]?.position ?? .zero))
        }
        // The fragment's ordinary roots are the ones `graft` gives back, in
        // the same order: a floating one's copy is moved off beside it.
        let ordinary = (fragment.childOrder[fragment.rootID] ?? []).filter { fragment.topics[$0]?.summary == nil }
        let grafted = graft(fragment, at: place) { document, made in
            for (original, copy) in zip(ordinary, made) {
                guard let topic = document.topics[original], topic.parent == nil else { continue }
                document.move([copy], to: .floating(self.shifted(topic.position ?? .zero)))
            }
        }
        if !grafted.isEmpty { select(Set(grafted)) }
    }

    private func shifted(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x + Self.pasteOffset, y: point.y + Self.pasteOffset)
    }

    // MARK: Grafting

    /// Graft a fragment's topics at a place as one step, with `then` done
    /// to the map in the same step. Returns the new ids of the ordinary
    /// topics put there: none when the place cannot take them.
    @discardableResult
    private func graft(_ fragment: MindMapDocument, at place: MapPlace,
                       then: (inout MindMapDocument, [String]) -> Void = { _, _ in }) -> [String] {
        let count = fragment.descendants(of: fragment.rootID).count + fragment.boundaries.count + fragment.relations.count
        let names = (0..<count).map { _ in newID() }
        var grafted: [String] = []
        change { document in
            var next = names.makeIterator()
            grafted = document.graft(fragment, at: place) { next.next() ?? "" }
            if !grafted.isEmpty { then(&document, grafted) }
        }
        return grafted.filter { document.topics[$0] != nil }
    }

    /// A fragment of topics each holding one picture, stored through the
    /// app as Picture… stores one. `nil` when none could be stored.
    private func pictureTopics(_ pictures: [(Data, String)]) -> MindMapDocument? {
        let sources = pictures.compactMap { data, mime in
            host?.editorHost?.editor(askingEditor, storeImage: data, mime: mime)
        }
        guard !sources.isEmpty else { return nil }
        return fragment(of: sources.enumerated().map { at, source in
            var topic = MapTopic(id: "picture\(at)")
            topic.image = Self.imageNode(source)
            return topic
        })
    }

    /// A fragment whose centre holds these topics, in order.
    private func fragment(of topics: [MapTopic]) -> MindMapDocument {
        var fragment = MindMapDocument(newID: { "fragment" })
        for var topic in topics {
            topic.parent = fragment.rootID
            fragment.topics[topic.id] = topic
            fragment.childOrder[fragment.rootID, default: []].append(topic.id)
        }
        return fragment
    }

    static func imageNode(_ source: String) -> JSONValue {
        .object(["type": .string("image"), "attrs": .object(["src": .string(source), "alt": .null, "title": .null])])
    }

    // MARK: Drags over the canvas

    /// What a drag carrying this may do on the map: nothing, or leave a
    /// copy, which is what a topic for a note and a picture are.
    func dragOperation(for pasteboard: NSPasteboard) -> NSDragOperation {
        guard isEditable else { return [] }
        if let dropped = pasteboard.string(forType: .sidebarNote) {
            // A map does not stand for itself.
            return dropped.isEmpty || dropped == noteID ? [] : .copy
        }
        return BlockEditorController.imageFiles(on: pasteboard).isEmpty ? [] : .copy
    }

    /// A drag is over the canvas at a point: where it would land is marked,
    /// as a dragged topic's landing is.
    func dragHovers(_ pasteboard: NSPasteboard, at point: CGPoint) -> NSDragOperation {
        let operation = dragOperation(for: pasteboard)
        drop = operation.isEmpty ? nil : landing(of: pasteboard, at: point)
        return operation
    }

    /// The drag left the canvas, or ended: nothing is marked.
    func dragEnded() {
        drop = nil
    }

    func takeDrop(from pasteboard: NSPasteboard, at point: CGPoint) -> Bool {
        drop = nil
        guard dragOperation(for: pasteboard) != [] else { return false }
        // A drop changes a map that may not have the keyboard, and does not
        // pass through `perform`: it hands over and settles as that does.
        prepareForChangeFromOutside()
        guard isEditable else { return false }
        if let dropped = pasteboard.string(forType: .sidebarNote) {
            guard !dropped.isEmpty, dropped != noteID, let landing = landing(of: pasteboard, at: point) else { return false }
            var topic = MapTopic(id: "note")
            topic.href = AppLink(noteID: dropped, blockID: nil).url.absoluteString
            let grafted = graft(fragment(of: [topic]), at: landing.place)
            if !grafted.isEmpty { select(Set(grafted)) }
            return !grafted.isEmpty
        }
        let files = BlockEditorController.imageFiles(on: pasteboard)
        let pictures = files.compactMap(Self.pictureFile(at:))
        guard !pictures.isEmpty else { return false }
        if let target = layout.topic(at: point) {
            // On a topic, the first picture becomes the topic's.
            guard let (data, mime) = pictures.first,
                let source = host?.editorHost?.editor(askingEditor, storeImage: data, mime: mime)
            else { return false }
            change { $0.update([target]) { $0.image = Self.imageNode(source) } }
            select([target])
            return true
        }
        guard let landing = landing(of: pasteboard, at: point), let topics = pictureTopics(pictures) else { return false }
        let grafted = graft(topics, at: landing.place)
        if !grafted.isEmpty { select(Set(grafted)) }
        return !grafted.isEmpty
    }

    /// Where what a drag carries would land: a picture on the topic under
    /// it, and anything else where `drop` puts something new the size of
    /// the topic it would make.
    private func landing(of pasteboard: NSPasteboard, at point: CGPoint) -> MapDrop? {
        var probe = MapTopic(id: "")
        if let dropped = pasteboard.string(forType: .sidebarNote) {
            probe.href = AppLink(noteID: dropped, blockID: nil).url.absoluteString
        } else {
            if let target = layout.topic(at: point) { return MapDrop(place: .child(of: target, at: nil, side: nil), mark: .onto(target)) }
            // A picture not yet loaded is measured at the size every such one has.
            probe.image = Self.imageNode("heracles-image://pending")
        }
        let size = measurer.box(of: probe, level: .other, look: document.look).size
        return document.drop(of: [], at: point, in: layout, reach: onMap(Self.dropReach), size: size, floats: letsTopicsFloat)
    }

    /// What a command does before it changes the map, for what changes it
    /// without one: every other view of the map hands over what it holds,
    /// and the menu, a note, a panel and a title being typed are settled.
    private func prepareForChangeFromOutside() {
        othersHandOver()
        closeMenu()
        closeNote()
        settlePanel()
        finishTyping(removingEmptyNew: true)
    }
}
