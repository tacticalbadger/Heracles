import AppKit

/// What a press of the mouse on a map has begun.
enum MapPress: Equatable {
    case none
    /// Pressed on a topic. A drag of it once the pointer has gone far
    /// enough; let go before then, a click, which selects that topic alone
    /// when `narrows`: it was one of several selected, and stayed so in
    /// case they were all to be dragged.
    case pending(id: String, start: CGPoint, narrows: Bool)
    /// Topics being dragged. `size` is the frame of the one pressed, which
    /// is the size of what is shown floating.
    case drag(ids: Set<String>, size: CGSize)
    /// A box being drawn from empty canvas, added to `base`.
    case box(start: CGPoint, base: Set<String>)
    /// Space is held: the canvas moves under the pointer, so the point
    /// pressed stays under it.
    case pan(last: CGPoint)
    /// A relationship being drawn from a topic.
    case relationship(from: String)
}

// What the mouse does on a map. The canvas calls these from mouseDown,
// mouseDragged and mouseUp with the pointer's place on the map, which is the
// layout's: there is no loop here waiting for events, so a test makes the
// same calls. Everything under the pointer is worked out from the layout,
// from the same places the canvas draws at.
extension MindMapController {
    /// How far the pointer goes, on the screen, before a press is a drag.
    static let dragSlop: CGFloat = 4
    /// How near a gap a drop takes it, on the screen.
    static let dropReach: CGFloat = 60
    /// How near a relationship's curve or a boundary's edge a click takes
    /// it, on the screen.
    static let lineReach: CGFloat = 6
    /// How far the ＋ is beyond the fold dot, along the way children grow.
    static let plusDistance: CGFloat = 22

    /// A measure on the screen, as so much of the map at this zoom.
    func onMap(_ screen: CGFloat) -> CGFloat {
        screen / max(zoom, 0.01)
    }

    /// How near a round thing drawn on the map a click takes it: the
    /// round thing as it is drawn, in the map's points, and a little more.
    /// It does not grow when the map is small on the screen, where it
    /// would reach over the topics beside it.
    private func reach(ofRadius radius: CGFloat) -> CGFloat {
        radius + 2
    }

    /// The fold dot a press takes: only one that is drawn, a folded
    /// topic's count always and an open topic's ring while that topic is
    /// under the pointer or selected, so that nothing is folded by a press
    /// on a dot that could not be seen. The nearest, the later on a tie.
    private func drawnToggle(at point: CGPoint) -> String? {
        let reach = reach(ofRadius: MapMetrics.standard.foldDotRadius)
        var found: (id: String, distance: CGFloat)?
        for id in layout.order {
            guard let middle = layout.toggles[id], let topic = document.topics[id],
                topic.folded || hovered == id || selection.contains(id)
            else { continue }
            let distance = hypot(point.x - middle.x, point.y - middle.y)
            if distance <= reach && distance <= (found?.distance ?? .infinity) { found = (id, distance) }
        }
        return found?.id
    }

    /// Where the ＋ is: beyond the fold dot of the one topic selected, on
    /// the side its children grow from. `nil` unless one topic alone is
    /// selected on a map that can be changed.
    var plusPoint: CGPoint? {
        // The outline makes rows with Return and Tab, and has no ＋.
        guard isEditable, !layout.isOutline, selection.count == 1, let id = selection.first, let frame = layout.frames[id] else { return nil }
        let distance = MapMetrics.standard.toggleDistance
        let toggle: CGPoint
        let way: CGPoint
        switch layout.growth[id] ?? .right {
        case .right: (toggle, way) = (CGPoint(x: frame.maxX + distance, y: frame.midY), CGPoint(x: 1, y: 0))
        case .left: (toggle, way) = (CGPoint(x: frame.minX - distance, y: frame.midY), CGPoint(x: -1, y: 0))
        case .down: (toggle, way) = (CGPoint(x: frame.midX, y: frame.maxY + distance), CGPoint(x: 0, y: 1))
        case .up: (toggle, way) = (CGPoint(x: frame.midX, y: frame.minY - distance), CGPoint(x: 0, y: -1))
        }
        let from = layout.toggles[id] ?? toggle
        return CGPoint(x: from.x + way.x * Self.plusDistance, y: from.y + way.y * Self.plusDistance)
    }

    /// The topic a relationship being drawn begins at.
    var relationshipStart: String? {
        if case .relationship(let from) = press { return from }
        return nil
    }

    // MARK: Down

    func pointerDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags, clicks: Int) {
        // As a command does: any other view of the map hands over first.
        othersHandOver()
        // Any press closes the menu opened with `/`, and settles a panel
        // before the press does anything: a transient popover says it
        // closed only after the click has acted.
        closeMenu()
        // The topic whose note was open: a press on its sign only closes it.
        let openNote = noteSheet?.topicID
        // The ＋ is the selected topic's: whether the press is on it is
        // asked before anything is settled, of the topic it is beside.
        let aimed = selection
        let onPlus = layout.topic(at: point) == nil
            && plusPoint.map { hypot(point.x - $0.x, point.y - $0.y) <= reach(ofRadius: MapMetrics.standard.plusRadius) } == true
        closeNote()
        settlePanel()
        // Whatever a mouse-up that never came could have left.
        press = .none
        drop = nil
        selectionBox = nil
        relationshipEnd = nil
        endTyping()
        // A press on the ＋ beside a topic just made and given nothing takes
        // that topic away, as settling does, and makes no child of the
        // topic before it.
        if onPlus, hasGone(aimed) { return }
        if isSpaceDown {
            press = .pan(last: point)
            return
        }
        if isDrawingRelationship {
            beginRelationship(at: point)
            return
        }
        // A point inside a topic is that topic's, whatever dot or ＋ is near.
        if let id = layout.topic(at: point) {
            pressTopic(id, at: point, modifiers: modifiers, clicks: clicks, noteWasOpen: openNote == id)
            return
        }
        if let plus = plusPoint, hypot(point.x - plus.x, point.y - plus.y) <= reach(ofRadius: MapMetrics.standard.plusRadius) {
            perform(.addChild)
            return
        }
        if let id = drawnToggle(at: point) {
            // Folding changes the document, which a map in the trash keeps.
            if id != document.rootID, let folded = document.topics[id]?.folded {
                change { $0.setFolded([id], !folded) }
            }
            return
        }
        let line = onMap(Self.lineReach)
        if let id = document.relation(at: point, in: layout, within: line, words: relationWordsSize) ?? layout.boundary(at: point, within: line) {
            // Not dragged: a press selects it, and a double-click types its words.
            if clicks >= 2, isEditable {
                beginTyping(id, at: point)
            } else if modifiers.contains(.shift) {
                select(selection.symmetricDifference([id]))
            } else {
                select([id])
            }
            return
        }
        if clicks >= 2, isEditable {
            // Not where a floating topic could not be seen, or in a list.
            if letsTopicsFloat { addFloatingTopic(at: point) }
            return
        }
        if !modifiers.contains(.shift) { select([]) }
        press = .box(start: point, base: modifiers.contains(.shift) ? selection : [])
    }

    /// A press on a topic: on one of its parts, or on the topic.
    private func pressTopic(_ id: String, at point: CGPoint, modifiers: NSEvent.ModifierFlags, clicks: Int, noteWasOpen: Bool) {
        guard let topic = document.topics[id], let frame = layout.frames[id], let box = box(of: id) else { return }
        func on(_ part: CGRect?) -> Bool {
            part?.offsetBy(dx: frame.minX, dy: frame.minY).contains(point) == true
        }
        if on(box.checkbox) {
            change { $0.update([id]) { $0.check = $0.check == .done ? .todo : .done } }
            return
        }
        if on(box.linkSign), let href = topic.href {
            host?.mindMap(self, open: href, beside: modifiers.contains(.command))
            return
        }
        if on(box.noteSign) {
            // The note is the selection's, as every command's target is. The
            // sign is a switch: a press on the sign of the note that was open
            // has closed it, and leaves it closed.
            select([id])
            if !noteWasOpen { perform(.note) }
            return
        }
        // One click on a marker changes it or takes it away. A second
        // click of a double-click is the topic's, as anywhere else on it.
        // Only a plain single click, on a topic that is already the only
        // thing selected: any other click on a marker is one on its topic.
        if clicks == 1, isEditable, modifiers.intersection([.shift, .command, .option, .control]).isEmpty, selection == [id],
            let index = box.markers.firstIndex(where: on), topic.markers.indices.contains(index)
        {
            showMarkerPicker(replacing: index, of: id, beside: box.markers[index].offsetBy(dx: frame.minX, dy: frame.minY))
            return
        }
        if clicks >= 2 {
            if TopicMeasurer.noteID(of: topic) != nil, let href = topic.href {
                host?.mindMap(self, open: href, beside: modifiers.contains(.command))
            } else if isEditable {
                beginTyping(id, at: point)
            } else {
                select([id])
            }
            return
        }
        if modifiers.contains(.shift) {
            select(selection.symmetricDifference([id]))
            return
        }
        // One of several selected stays so until the button is let go, in
        // case it is the first of a drag of them all.
        let narrows = selection.contains(id) && selection.count > 1
        if !selection.contains(id) { select([id]) }
        // The centre is never dragged, nor a branch shown alone, and on a
        // map in the trash nothing is.
        if isEditable, id != document.rootID, id != branch {
            press = .pending(id: id, start: point, narrows: narrows)
        } else if narrows {
            select([id])
        }
    }

    /// A topic floating where the canvas was double-clicked, centred there
    /// and ready to type. It and its first title are one step, as a topic
    /// made by a key is.
    func addFloatingTopic(at point: CGPoint) {
        let probe = MapTopic(id: "")
        let size = measurer.box(of: probe, level: .other, look: document.look, isRoot: false).size
        let corner = CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2)
        let id = newID()
        beginStep()
        changeWithinStep { $0.addFloating(at: corner) { id } }
        guard document.topics[id] != nil else {
            forgetStep()
            return
        }
        select([id])
        beginTyping(id, isNew: true)
        // As for any topic just made: one that could not be given the
        // caret does not show, and is not left there.
        if typing != id, !revertStep() { changeWithinStep { $0.remove([id]) } }
    }

    private func beginRelationship(at point: CGPoint) {
        guard isEditable, let id = layout.topic(at: point) else {
            // A press on nothing draws nothing, and the pointer selects again.
            isDrawingRelationship = false
            return
        }
        press = .relationship(from: id)
        relationshipEnd = point
    }

    // MARK: Dragged

    func pointerDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        switch press {
        case .none:
            break
        case .pending(let id, let start, _):
            guard hypot(point.x - start.x, point.y - start.y) * zoom >= Self.dragSlop, let frame = layout.frames[id] else { return }
            // The selection when the topic is in it, and else the topic
            // alone, which became the selection when it was pressed.
            let ids = selection.contains(id) ? Set(selection.filter { document.topics[$0] != nil && $0 != document.rootID }) : [id]
            if !selection.contains(id) { select([id]) }
            press = .drag(ids: ids, size: frame.size)
            updateDrop(at: point)
        case .drag:
            updateDrop(at: point)
        case .box(let start, let base):
            let box = CGRect(x: min(start.x, point.x), y: min(start.y, point.y), width: abs(point.x - start.x),
                             height: abs(point.y - start.y))
            selectionBox = box
            select(base.union(layout.topics(in: box)))
        case .pan(let last):
            viewport.pan(by: CGSize(width: last.x - point.x, height: last.y - point.y))
        case .relationship:
            relationshipEnd = point
        }
    }

    /// Work out where what is dragged would land if let go here. Nothing
    /// is changed in the map until it is.
    private func updateDrop(at point: CGPoint) {
        guard case .drag(let ids, let size) = press else { return }
        // In the outline a row goes by rows, and nothing floats from a
        // branch shown alone.
        drop = document.drop(of: ids, at: point, in: layout, reach: onMap(Self.dropReach), size: size, floats: letsTopicsFloat)
    }

    // MARK: Up

    func pointerUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        let ended = press
        let landing = drop
        press = .none
        drop = nil
        selectionBox = nil
        switch ended {
        case .none, .pan:
            break
        case .pending(let id, _, let narrows):
            if narrows { select([id]) }
        case .drag(let ids, _):
            guard let landing else { return }
            if modifiers.contains(.option) {
                copy(ids, to: landing.place)
            } else {
                change { $0.move(ids, to: landing.place) }
                select(ids)
            }
        case .box:
            break
        case .relationship(let from):
            relationshipEnd = nil
            isDrawingRelationship = false
            guard let to = layout.topic(at: point), to != from else { return }
            let id = newID()
            var made: String?
            change { made = $0.addRelation(from: from, to: to) { id } }
            if let made, document.relations.contains(where: { $0.id == made }) { select([made]) }
        }
    }

    /// Put a copy of topics and everything under them at a place, as one
    /// step, and select what was put there.
    private func copy(_ ids: Set<String>, to drop: MapPlace) {
        // A drop counts its parent's children without what is dragged, as
        // a move takes it out first. A copy leaves it where it is, and so
        // is put before the same child counted with it.
        var place = drop
        if case .child(let parent, let index?, let side) = drop {
            let all = document.children(of: parent)
            let kept = all.filter { !ids.contains($0) }
            place = .child(of: parent, at: index < kept.count ? all.firstIndex(of: kept[index]) : nil, side: side)
        }
        let fragment = document.fragment(of: ids)
        // Every id the copy takes is made before the change, which must
        // make the same map each time it is run.
        let count = fragment.descendants(of: fragment.rootID).count + fragment.boundaries.count + fragment.relations.count
        let names = (0..<count).map { _ in newID() }
        var grafted: [String] = []
        change { document in
            var next = names.makeIterator()
            grafted = document.graft(fragment, at: place) { next.next() ?? "" }
        }
        if !grafted.isEmpty { select(Set(grafted)) }
    }

    // MARK: Escape

    /// Let go of what the mouse is doing with nothing done: Escape, or the
    /// responder chain's Cancel. The next letting go of the button does
    /// nothing. False when nothing was in hand, and Escape goes on to mean
    /// what it means with no drag.
    @discardableResult
    func cancelPointer() -> Bool {
        let ended = press
        let wasDrawing = isDrawingRelationship
        press = .none
        drop = nil
        selectionBox = nil
        relationshipEnd = nil
        isDrawingRelationship = false
        switch ended {
        case .none, .pending:
            return wasDrawing
        case .box(_, let base):
            // As the selection was before the box.
            select(base)
            return true
        case .drag, .pan, .relationship:
            return true
        }
    }

    // MARK: The pointer moving

    /// The pointer moved with no button down: its topic shows its fold
    /// dot, and so does the topic whose dot it is over.
    func pointerMoved(to point: CGPoint) {
        hovered = layout.topic(at: point) ?? layout.toggle(at: point, within: reach(ofRadius: MapMetrics.standard.foldDotRadius))
    }

    // MARK: Drawing again

    /// Draw again where a drop's mark was and where it is.
    func redraw(drop old: MapDrop?, _ new: MapDrop?) {
        redraw(rects: [old, new].compactMap { drop in
            guard let drop else { return nil }
            return markRect(of: drop.mark)
        })
    }

    /// What a mark covers, with its lines, which are as wide on the screen
    /// whatever the zoom.
    private func markRect(of mark: MapDrop.Mark) -> CGRect? {
        let edge = onMap(6)
        switch mark {
        case .onto(let id):
            return layout.frames[id]?.insetBy(dx: -6 - edge, dy: -6 - edge)
        case .gap(let one, let two):
            return CGRect(x: min(one.x, two.x), y: min(one.y, two.y), width: abs(two.x - one.x), height: abs(two.y - one.y))
                .insetBy(dx: -edge, dy: -edge)
        case .float(let rect):
            return rect.insetBy(dx: -edge, dy: -edge)
        }
    }

    /// Draw again where the line being drawn was and where it is, with the
    /// topic it began at and the topics under its ends, which are outlined.
    func redrawRelationshipLine(from old: CGPoint?, to new: CGPoint?) {
        guard let start = relationshipStart.flatMap({ layout.frames[$0] }) else {
            canvas.needsDisplay = true
            return
        }
        let edge = onMap(4)
        var rects: [CGRect] = []
        for end in [old, new].compactMap({ $0 }) {
            rects.append(start.union(CGRect(origin: end, size: .zero)).insetBy(dx: -edge, dy: -edge))
            if let id = layout.topic(at: end), let frame = layout.frames[id] { rects.append(frame.insetBy(dx: -4 - edge, dy: -4 - edge)) }
        }
        redraw(rects: rects)
    }
}
