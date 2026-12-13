import CoreGraphics
import Foundation

// What is done to a board. Each of these changes the document and nothing
// else: a view is made to match afterwards, and whoever calls one of them
// keeps the step for Undo.
extension BoardDocument {
    private func index(_ id: String) -> Int? {
        items.firstIndex { $0.id == id }
    }

    /// Put a thing on the board, in front of everything.
    mutating func add(_ item: BoardItem) {
        items.append(item)
    }

    /// Take things off the board. An arrow that was on one of them, and is
    /// not itself taken, keeps that end where it was, as a point.
    mutating func remove(_ ids: Set<String>, _ layout: BoardLayout) {
        guard items.contains(where: { ids.contains($0.id) }) else { return }
        for index in items.indices where !ids.contains(items[index].id) {
            guard case .arrow(var from, var to, let heads, let color) = items[index].kind,
                let ends = ends(of: items[index], layout)
            else { continue }
            if case .item(let id) = from, ids.contains(id) { from = .point(ends.from) }
            if case .item(let id) = to, ids.contains(id) { to = .point(ends.to) }
            items[index].kind = .arrow(from: from, to: to, heads: heads, color: color)
        }
        items.removeAll { ids.contains($0.id) }
        dissolveGroupsOfOne()
    }

    /// Move things. An arrow's end that is on a thing follows that thing
    /// and is not moved here: only its ends that are points move, and only
    /// when the arrow itself is among what is moved.
    mutating func move(_ ids: Set<String>, by offset: CGSize) {
        guard offset != .zero else { return }
        func moved(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x + offset.width, y: point.y + offset.height) }
        func moved(_ end: BoardEnd) -> BoardEnd {
            if case .point(let point) = end { return .point(moved(point)) }
            return end
        }
        for index in items.indices where ids.contains(items[index].id) {
            switch items[index].kind {
            case .card(let frame, let color, let blocks):
                items[index].kind = .card(frame: frame.offsetBy(dx: offset.width, dy: offset.height), color: color, blocks: blocks)
            case .link(let origin, let width, let noteID):
                items[index].kind = .link(origin: moved(origin), width: width, noteID: noteID)
            case .shape(let frame, let shape, let color):
                items[index].kind = .shape(frame: frame.offsetBy(dx: offset.width, dy: offset.height), shape: shape, color: color)
            case .arrow(let from, let to, let heads, let color):
                items[index].kind = .arrow(from: moved(from), to: moved(to), heads: heads, color: color)
            case .ink(let points, let width, let color):
                items[index].kind = .ink(points: points.map(moved), width: width, color: color)
            case .unknown:
                break
            }
        }
    }

    /// Give a thing a new frame. A card takes its width from it, and its
    /// height as the least it may be. A link takes its place and width.
    /// Nothing is made smaller than the least a thing may be.
    mutating func resize(_ id: String, to frame: CGRect) {
        guard let index = index(id) else { return }
        let width = max(frame.width, Self.leastSide)
        switch items[index].kind {
        case .card(_, let color, let blocks):
            items[index].kind = .card(
                frame: CGRect(x: frame.minX, y: frame.minY, width: width, height: max(frame.height, 0)), color: color, blocks: blocks)
        case .link(_, _, let noteID):
            items[index].kind = .link(origin: frame.origin, width: width, noteID: noteID)
        case .shape(_, let shape, let color):
            items[index].kind = .shape(
                frame: CGRect(x: frame.minX, y: frame.minY, width: width, height: max(frame.height, Self.leastSide)),
                shape: shape, color: color)
        case .arrow, .ink, .unknown:
            break
        }
    }

    /// Colour things. A card can also have none. A shape, an arrow and a
    /// stroke always have one, so `nil` leaves theirs as it is.
    /// Which ends of these arrows have a head. Nothing else has any.
    mutating func setHeads(_ heads: BoardHeads, of ids: Set<String>) {
        for index in items.indices where ids.contains(items[index].id) {
            guard case .arrow(let from, let to, _, let color) = items[index].kind else { continue }
            items[index].kind = .arrow(from: from, to: to, heads: heads, color: color)
        }
    }

    mutating func setColor(_ color: BoardColor?, of ids: Set<String>) {
        for index in items.indices where ids.contains(items[index].id) {
            switch items[index].kind {
            case .card(let frame, _, let blocks):
                items[index].kind = .card(frame: frame, color: color, blocks: blocks)
            case .shape(let frame, let shape, let old):
                items[index].kind = .shape(frame: frame, shape: shape, color: color ?? old)
            case .arrow(let from, let to, let heads, let old):
                items[index].kind = .arrow(from: from, to: to, heads: heads, color: color ?? old)
            case .ink(let points, let width, let old):
                items[index].kind = .ink(points: points, width: width, color: color ?? old)
            case .link, .unknown:
                break
            }
        }
    }

    /// Put things in front of all the others, in the order they had among
    /// themselves.
    mutating func bringToFront(_ ids: Set<String>) {
        items = items.filter { !ids.contains($0.id) } + items.filter { ids.contains($0.id) }
    }

    mutating func sendToBack(_ ids: Set<String>) {
        items = items.filter { ids.contains($0.id) } + items.filter { !ids.contains($0.id) }
    }

    /// Make one group of these things and of every group any of them is
    /// in. One thing alone is no group.
    mutating func group(_ ids: Set<String>, as groupID: String = UUID().uuidString.lowercased()) {
        let members = withGroups(ids)
        guard items.filter({ members.contains($0.id) && !$0.kind.isUnknown }).count > 1 else { return }
        for index in items.indices where members.contains(items[index].id) && !items[index].kind.isUnknown {
            items[index].group = groupID
        }
    }

    /// Take apart every group any of these things is in.
    mutating func ungroup(_ ids: Set<String>) {
        let members = withGroups(ids)
        for index in items.indices where members.contains(items[index].id) {
            items[index].group = nil
        }
    }

    private mutating func dissolveGroupsOfOne() {
        var sizes: [String: Int] = [:]
        for group in items.compactMap(\.group) { sizes[group, default: 0] += 1 }
        for index in items.indices where items[index].group.map({ sizes[$0] == 1 }) ?? false {
            items[index].group = nil
        }
    }

    /// Put an arrow's end on a thing, or at a point.
    mutating func setEnd(_ end: BoardEnd, ofArrow id: String, from isFrom: Bool) {
        guard let index = index(id), case .arrow(let from, let to, let heads, let color) = items[index].kind else { return }
        items[index].kind = .arrow(from: isFrom ? end : from, to: isFrom ? to : end, heads: heads, color: color)
    }

    /// What a copy of these things carries, in their order. An arrow's end
    /// on a thing that is not copied becomes a point where it was, and one
    /// thing of a group, copied without the others, is in no group.
    func copied(_ ids: Set<String>, _ layout: BoardLayout) -> BoardDocument {
        var copy = BoardDocument(items: items.filter { ids.contains($0.id) && !$0.kind.isUnknown })
        for index in copy.items.indices {
            guard case .arrow(var from, var to, let heads, let color) = copy.items[index].kind,
                let ends = ends(of: copy.items[index], layout)
            else { continue }
            if case .item(let id) = from, !ids.contains(id) { from = .point(ends.from) }
            if case .item(let id) = to, !ids.contains(id) { to = .point(ends.to) }
            copy.items[index].kind = .arrow(from: from, to: to, heads: heads, color: color)
        }
        copy.dissolveGroupsOfOne()
        return copy
    }

    /// Put a copy on the board, in front, moved by `offset`. Every thing
    /// gets an id of its own, and the copies' arrows and groups are among
    /// the copies. Returns the new ids.
    @discardableResult
    mutating func paste(
        _ copy: BoardDocument, by offset: CGSize, newID: () -> String = { UUID().uuidString.lowercased() }
    ) -> Set<String> {
        var names: [String: String] = [:]
        for item in copy.items { names[item.id] = newID() }
        var groups: [String: String] = [:]
        for group in copy.items.compactMap(\.group) where groups[group] == nil { groups[group] = newID() }
        func renamed(_ end: BoardEnd) -> BoardEnd {
            if case .item(let id) = end, let name = names[id] { return .item(name) }
            return end
        }
        var fresh = copy
        for index in fresh.items.indices {
            fresh.items[index].id = names[fresh.items[index].id] ?? newID()
            fresh.items[index].group = fresh.items[index].group.flatMap { groups[$0] }
            if case .arrow(let from, let to, let heads, let color) = fresh.items[index].kind {
                fresh.items[index].kind = .arrow(from: renamed(from), to: renamed(to), heads: heads, color: color)
            }
        }
        let ids = Set(fresh.items.map(\.id))
        fresh.move(ids, by: offset)
        items.append(contentsOf: fresh.items)
        return ids
    }
}
