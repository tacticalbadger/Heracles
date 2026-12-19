import Foundation

/// Questions of the tree. Each walk keeps a stack or a list of its own, so
/// that none recurses over the map's nesting.
extension MindMapDocument {
    func topic(_ id: String) -> MapTopic? {
        topics[id]
    }

    /// A topic's children in order, without its summaries' topics.
    func children(of id: String) -> [String] {
        (childOrder[id] ?? []).filter { topics[$0]?.summary == nil }
    }

    /// The topics of the summaries whose parent it is, in order.
    func summaries(of id: String) -> [String] {
        (childOrder[id] ?? []).filter { topics[$0]?.summary != nil }
    }

    /// Nearest first. The walk stops after as many steps as there are
    /// topics, so that a ring left by a mistake cannot hang it.
    func ancestors(of id: String) -> [String] {
        var ancestors: [String] = []
        var at = topics[id]?.parent
        while let parent = at, ancestors.count < topics.count {
            ancestors.append(parent)
            at = topics[parent]?.parent
        }
        return ancestors
    }

    /// 0 for the centre and for a floating topic.
    func depth(of id: String) -> Int {
        ancestors(of: id).count
    }

    /// Everything under a topic, depth first in the order it is written,
    /// summaries' topics too, and not the topic itself.
    func descendants(of id: String) -> [String] {
        var found: [String] = []
        var stack = Array((childOrder[id] ?? []).reversed())
        while let next = stack.popLast() {
            found.append(next)
            stack.append(contentsOf: (childOrder[next] ?? []).reversed())
        }
        return found
    }

    /// True when no ancestor is folded.
    func isVisible(_ id: String) -> Bool {
        !ancestors(of: id).contains { topics[$0]?.folded == true }
    }

    /// Those of some topics with no ancestor among them, in the map's order.
    func roots(of ids: Set<String>) -> [String] {
        allTopics.filter { id in ids.contains(id) && !ancestors(of: id).contains(where: ids.contains) }
    }

    /// Every topic: the centre and what is under it, depth first, then each
    /// floating topic and what is under it. The order they are written in.
    var allTopics: [String] {
        var found: [String] = []
        found.reserveCapacity(topics.count)
        var stack = Array(([rootID] + floating).reversed())
        while let next = stack.popLast() {
            found.append(next)
            stack.append(contentsOf: (childOrder[next] ?? []).reversed())
        }
        return found
    }

    func plainTitle(of id: String) -> String {
        Self.plainText(topics[id]?.title ?? [])
    }

    /// A child of the centre.
    func isMain(_ id: String) -> Bool {
        topics[id]?.parent == rootID
    }

    /// The side of a child of the centre when the centre's shape in effect
    /// is `map`: its own, or with none, right while the right has no more
    /// than the left, counting the children before it. A summary's topic is
    /// on the side of what it sums up. `nil` for every other topic.
    ///
    /// The layout asks this too: it is the one place the rule lives. Each
    /// call counts the centre's children, so something that asks for many
    /// topics takes `mainSides` once instead.
    func side(of id: String) -> MapSide? {
        guard topics[id]?.parent == rootID else { return nil }
        return mainSides[id]
    }

    /// The side of every child of the centre, as `side(of:)` gives it,
    /// worked out in one pass. Empty when the centre's shape in effect is
    /// not `map`.
    var mainSides: [String: MapSide] {
        guard structure(of: rootID) == .map else { return [:] }
        var sides: [String: MapSide] = [:]
        var right = 0, left = 0
        for child in children(of: rootID) {
            let side = topics[child]?.side ?? (right <= left ? .right : .left)
            sides[child] = side
            if side == .right { right += 1 } else { left += 1 }
        }
        for summary in summaries(of: rootID) {
            sides[summary] = topics[summary]?.summary?.first.flatMap { sides[$0] }
        }
        return sides
    }

    /// The siblings a topic is stacked with, in order, itself among them:
    /// its parent's children, and for a topic with a side, those on its
    /// side. The centre, a floating topic and a summary's topic are stacked
    /// alone.
    ///
    /// Each call goes through its parent's children, and for a main topic
    /// counts the sides, so something that asks for many topics takes
    /// `mainSides` once and the children of each parent once instead.
    func run(of id: String) -> [String] {
        guard let topic = topics[id] else { return [] }
        guard let parent = topic.parent, topic.summary == nil else { return [id] }
        let siblings = children(of: parent)
        guard parent == rootID else { return siblings }
        let sides = mainSides
        guard let side = sides[id] else { return siblings }
        return siblings.filter { sides[$0] == side }
    }

    /// Its own, or the nearest ancestor's; with none, `map` under the
    /// centre and `right` under a floating topic.
    func structure(of id: String) -> MapStructure {
        if let own = topics[id]?.structure { return own }
        let above = ancestors(of: id)
        if let inherited = above.lazy.compactMap({ self.topics[$0]?.structure }).first { return inherited }
        return (above.last ?? id) == rootID ? .map : .right
    }

    /// Its own, or the nearest ancestor's.
    func color(of id: String) -> BoardColor? {
        if let own = topics[id]?.color { return own }
        return ancestors(of: id).lazy.compactMap { self.topics[$0]?.color }.first
    }
}

extension MapTopic {
    /// Nothing a person gave it: no title, marker, label, picture, link or
    /// note. A checkbox or a colour alone is nothing. A topic just made is
    /// taken away when its typing ends with nothing, and is not saved while
    /// it has nothing: one answer for both, so they cannot disagree.
    var hasNothing: Bool {
        title.isEmpty && markers.isEmpty && labels.isEmpty && image == nil && (href ?? "").isEmpty && note.isEmpty
    }
}
