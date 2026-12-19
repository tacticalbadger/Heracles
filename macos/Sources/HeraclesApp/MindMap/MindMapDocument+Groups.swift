import CoreGraphics
import Foundation

// What is done between topics, and copies: relationships, boundaries,
// summaries, a fragment and its graft. They end with `finish()`, as every
// edit in `MindMapDocument+Editing.swift` does, and share its helpers.
extension MindMapDocument {
    // MARK: Between topics

    /// An arrow from one topic to another. `nil` for one topic twice, for
    /// one that is not there, and when one already goes that way.
    @discardableResult
    mutating func addRelation(from: String, to: String, newID: () -> String) -> String? {
        guard from != to, topics[from] != nil, topics[to] != nil,
            !relations.contains(where: { $0.from == from && $0.to == to })
        else { return nil }
        let id = newID()
        guard !isTaken(id) else { return nil }
        relations.append(MapRelation(id: id, from: from, to: to))
        finish()
        return id
    }

    /// A boundary round the least run of siblings holding every root of
    /// `ids`, widened past any group it would cut across. `nil` unless they
    /// can be grouped, and when a boundary is round that run already.
    @discardableResult
    mutating func addBoundary(around ids: Set<String>, newID: () -> String) -> String? {
        guard let run = groupRun(ids) else { return nil }
        let members = Set(run)
        guard !boundaries.contains(where: { Set($0.topics) == members }) else { return nil }
        let id = newID()
        guard !isTaken(id) else { return nil }
        boundaries.append(MapBoundary(id: id, topics: run))
        finish()
        return id
    }

    /// A summary of the least run of siblings holding every root of `ids`,
    /// widened as a boundary is. Returns its topic's id. `nil` unless they
    /// can be grouped, and when a summary of that run is there already.
    @discardableResult
    mutating func addSummary(of ids: Set<String>, newID: () -> String) -> String? {
        guard let run = groupRun(ids), let parent = topics[run[0]]?.parent else { return nil }
        let members = Set(run)
        guard !summaries(of: parent).contains(where: { Set(topics[$0]?.summary ?? []) == members }) else { return nil }
        let id = newID()
        guard !isTaken(id) else { return nil }
        var topic = MapTopic(id: id, parent: parent)
        topic.summary = run
        topics[id] = topic
        childOrder[parent, default: []].append(id)
        finish()
        return id
    }

    /// Whether these topics can share a boundary or a summary: their roots
    /// are ordinary children of one parent, and on one side of a map.
    func canGroup(_ ids: Set<String>) -> Bool {
        let roots = roots(of: ids)
        guard let first = roots.first, let parent = topics[first]?.parent else { return false }
        let sides = parent == rootID ? mainSides : [:]
        return roots.allSatisfy { id in
            topics[id]?.parent == parent && topics[id]?.summary == nil && sides[id] == sides[first]
        }
    }

    /// The run a new group of these topics covers: from the first root to
    /// the last along their run, widened until it cuts across no boundary
    /// or summary of the same siblings, though it may lie inside one or
    /// hold one. `nil` unless they can be grouped.
    private func groupRun(_ ids: Set<String>) -> [String]? {
        guard canGroup(ids) else { return nil }
        let roots = roots(of: ids)
        let line = run(of: roots[0])
        var place: [String: Int] = [:]
        for (at, id) in line.enumerated() { place[id] = at }
        let ends = roots.compactMap { place[$0] }
        guard var low = ends.min(), var high = ends.max() else { return nil }

        var spans: [(low: Int, high: Int)] = []
        func span(_ names: [String]) {
            let at = names.compactMap { place[$0] }
            if let low = at.min(), let high = at.max() { spans.append((low, high)) }
        }
        for boundary in boundaries { span(boundary.topics) }
        if let parent = topics[roots[0]]?.parent {
            for summary in summaries(of: parent) { span(topics[summary]?.summary ?? []) }
        }
        var widened = true
        while widened {
            widened = false
            for other in spans where other.low <= high && other.high >= low {
                let inside = other.low >= low && other.high <= high
                let around = other.low <= low && other.high >= high
                guard !inside, !around else { continue }
                low = min(low, other.low)
                high = max(high, other.high)
                widened = true
            }
        }
        return Array(line[low...high])
    }

    // MARK: Copies

    /// A map whose centre is a new untitled topic, `fragment`, with copies
    /// of the roots of `ids` as its children in the map's order: their ids
    /// kept, and their own fields but the side, the position and what a
    /// summary's topic sums up, with everything under them as it is. It
    /// takes the boundaries and relationships that lie wholly inside what
    /// is copied; the summaries come with the topics under the roots.
    func fragment(of ids: Set<String>) -> MindMapDocument {
        let roots = roots(of: ids)
        var copy = MindMapDocument(newID: { "fragment" })
        copy.look = look
        // Its children are one list with no sides, so that a boundary or a
        // summary across several of them is not split by the sides a map's
        // centre would give them.
        copy.topics[copy.rootID]?.structure = .right
        var copied = Set<String>()
        // A summary all of whose topics are copied lies wholly inside the
        // copy, and comes with them, its own topic and what is under it too.
        // Its topic may be one of the roots, selected with its run.
        let summaries = summariesWhollyIn(Set(roots))
        let ordinary = roots.filter { !summaries.contains($0) }
        for root in ordinary + summaries {
            guard var topic = topics[root] else { continue }
            topic.parent = copy.rootID
            topic.side = nil
            topic.position = nil
            if !summaries.contains(root) { topic.summary = nil }
            copy.topics[root] = topic
            copied.insert(root)
            copy.childOrder[root] = childOrder[root]
            for id in descendants(of: root) {
                copy.topics[id] = topics[id]
                copy.childOrder[id] = childOrder[id]
                copied.insert(id)
            }
        }
        if !roots.isEmpty { copy.childOrder[copy.rootID] = ordinary + summaries }
        copy.boundaries = boundaries.filter { !$0.topics.isEmpty && $0.topics.allSatisfy(copied.contains) }
        copy.relations = relations.filter { copied.contains($0.from) && copied.contains($0.to) }
        copy.makeWhole()
        return copy
    }

    /// Put a copy of a fragment's centre's children at `place`. Every topic,
    /// boundary and relationship gets a new id from `newID`, in the
    /// fragment's order; the topics keep what they carry, and the roots that
    /// become main topics of a map take one side together: the place's, or
    /// the side with fewer. Returns the new ids of the ordinary children:
    /// `[]`, with nothing changed, when the place's parent is not there,
    /// when a topic would lie deeper than the limit, or when `newID` gives
    /// a name that is taken.
    @discardableResult
    mutating func graft(_ fragment: MindMapDocument, at place: MapPlace, newID: () -> String) -> [String] {
        let roots = fragment.childOrder[fragment.rootID] ?? []
        guard !roots.isEmpty, fits(roots.map { fragment.height(of: $0) }, at: place, outside: []) else { return [] }

        let order = fragment.descendants(of: fragment.rootID)
        var names: [String: String] = [:]
        var given = Set<String>()
        func name() -> String? {
            let id = newID()
            return !isTaken(id) && given.insert(id).inserted ? id : nil
        }
        for id in order {
            guard let new = name() else { return [] }
            names[id] = new
        }
        var newBoundaries: [MapBoundary] = []
        for boundary in fragment.boundaries {
            guard let new = name() else { return [] }
            newBoundaries.append(MapBoundary(id: new, topics: boundary.topics.compactMap { names[$0] }, title: boundary.title,
                                             color: boundary.color))
        }
        var newRelations: [MapRelation] = []
        for relation in fragment.relations {
            // One that names a topic the fragment does not hold is let go.
            guard let from = names[relation.from], let to = names[relation.to] else { continue }
            guard let new = name() else { return [] }
            newRelations.append(MapRelation(id: new, from: from, to: to, title: relation.title))
        }

        for id in order {
            guard var topic = fragment.topics[id], let new = names[id] else { continue }
            topic.id = new
            topic.parent = topic.parent.flatMap { names[$0] }
            topic.summary = topic.summary.map { $0.compactMap { names[$0] } }
            topics[new] = topic
            if let children = fragment.childOrder[id] { childOrder[new] = children.compactMap { names[$0] } }
        }
        let grafted = roots.compactMap { names[$0] }
        if case .child(rootID, _, _) = place { pinMainSides() }
        put(grafted, at: place, sides: [:])
        boundaries += newBoundaries
        relations += newRelations
        finish()
        // A summary's topic that came with them is not one of what was put.
        return roots.filter { fragment.topics[$0]?.summary == nil }.compactMap { names[$0] }
    }
}
