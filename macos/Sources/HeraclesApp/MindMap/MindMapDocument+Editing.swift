import CoreGraphics
import Foundation

/// Where something is put on a map.
enum MapPlace: Equatable, Sendable {
    /// Among a topic's children. `at` counts its children as `children(of:)`
    /// gives them, both sides of a map together, once what is moved is
    /// taken out; `nil` is after the last. `side` is the side a new main
    /// topic of a map takes.
    case child(of: String, at: Int?, side: MapSide?)
    /// Floating, with its top left corner at this point.
    case floating(CGPoint)
}

/// A boundary or a summary, named while its topics are moved: a boundary
/// by where it is in the list, a summary by its topic.
private enum MapGroup: Hashable {
    case boundary(Int)
    case summary(String)
}

// What is done to a map. Each of these changes the value and nothing else,
// and ends with `finish()`, which unfolds what nothing may fold and makes
// the map whole, so that it is what reading its own document back would give. Whoever calls one keeps the step for Undo.
//
// Nothing here recurses over the map's nesting, and a move or a copy goes
// through what it touches a fixed number of times, so that a branch of
// thousands of topics is not quadratic.
extension MindMapDocument {
    /// The colours new main topics take in turn.
    static let branchColors: [BoardColor] = [.blue, .green, .orange, .purple, .red, .teal, .pink, .yellow, .gray]

    /// How far below the one before it each of several floating topics is
    /// put, so that they do not lie on top of one another.
    static let floatingStep: CGFloat = 48

    // MARK: Adding

    /// A new topic under `parent`, at `index` among its children or last.
    /// `nil` when the parent is not there or the new topic would lie deeper
    /// than the limit.
    @discardableResult
    mutating func addChild(of parent: String, at index: Int? = nil, side: MapSide? = nil, newID: () -> String) -> String? {
        guard topics[parent] != nil, depth(of: parent) < Self.depthLimit else { return nil }
        let id = newID()
        guard !isTaken(id) else { return nil }
        if parent == rootID { pinMainSides() }
        var topic = MapTopic(id: id, parent: parent)
        // Every main topic gets a colour of its own, whatever the centre's
        // shape; only a map has sides.
        if parent == rootID {
            topic.color = branchColor()
            if isTwoSided { topic.side = side ?? sideWithFewer(sideCounts()) }
        }
        topics[id] = topic
        insert([id], under: parent, at: index)
        topics[parent]?.folded = false
        finish()
        return id
    }

    /// A new topic beside `id`, below it or above it. On the centre it is a
    /// child; beside a floating topic it floats 48 below it, or above it.
    /// A summary's topic has no siblings.
    @discardableResult
    mutating func addSibling(of id: String, above: Bool = false, newID: () -> String) -> String? {
        guard let topic = topics[id], topic.summary == nil else { return nil }
        if id == rootID { return addChild(of: id, newID: newID) }
        guard let parent = topic.parent else {
            let new = newID()
            guard !isTaken(new) else { return nil }
            let from = topic.position ?? .zero
            var sibling = MapTopic(id: new)
            sibling.position = Self.held(CGPoint(x: from.x, y: from.y + (above ? -Self.floatingStep : Self.floatingStep)))
            topics[new] = sibling
            let at = floating.firstIndex(of: id) ?? floating.count
            floating.insert(new, at: above ? at : at + 1)
            finish()
            return new
        }
        guard let at = children(of: parent).firstIndex(of: id) else { return nil }
        return addChild(of: parent, at: above ? at : at + 1, side: side(of: id), newID: newID)
    }

    /// A new topic in the place of `id`, with its side or its position, and
    /// `id` its only child. A boundary or a summary round `id` is round the
    /// new topic instead, which holds it. Not for the centre, a summary's
    /// topic, or a branch already at the limit.
    @discardableResult
    mutating func addParent(of id: String, newID: () -> String) -> String? {
        guard id != rootID, let old = topics[id], old.summary == nil,
            depth(of: id) + 1 + height(of: id) <= Self.depthLimit
        else { return nil }
        let new = newID()
        guard !isTaken(new) else { return nil }
        if old.parent == rootID { pinMainSides() }
        var topic = MapTopic(id: new, parent: old.parent)
        topic.side = topics[id]?.side
        if let parent = old.parent {
            childOrder[parent] = childOrder[parent]?.map { $0 == id ? new : $0 }
        } else {
            topic.position = old.position
            floating = floating.map { $0 == id ? new : $0 }
        }
        if old.parent == rootID {
            topic.color = branchColor()
        }
        topics[new] = topic
        topics[id]?.parent = new
        topics[id]?.side = nil
        topics[id]?.position = nil
        childOrder[new] = [id]
        renameInGroups([id: [new]])
        finish()
        return new
    }

    /// A new floating topic with its top left corner at `point`.
    @discardableResult
    mutating func addFloating(at point: CGPoint, newID: () -> String) -> String {
        let id = newID()
        // An id that is taken already would make two topics one; it is
        // given back with nothing made.
        guard !isTaken(id) else { return id }
        var topic = MapTopic(id: id)
        topic.position = Self.held(point)
        topics[id] = topic
        floating.append(id)
        finish()
        return id
    }

    /// Make here a topic that `other`, another reading of the same map,
    /// holds and this one does not: where it is there, by the edit that
    /// made it there, and with what it carries there. For a topic just made
    /// in one view, which is in no save while it has nothing, when another
    /// view's map is read in over it. False, with nothing changed, when
    /// its place is not here: its parent, the topic it was made over, or
    /// the topics it sums up.
    mutating func adopt(_ id: String, from other: MindMapDocument) -> Bool {
        guard !isTaken(id), let theirs = other.topics[id] else { return false }
        var made = self
        let new: String?
        if let names = theirs.summary {
            new = made.addSummary(of: Set(names.filter { made.topics[$0] != nil })) { id }
        } else if let under = other.childOrder[id], !under.isEmpty {
            // A parent made over a topic, which is all it holds.
            guard under.count == 1 else { return false }
            new = made.addParent(of: under[0]) { id }
        } else if let parent = theirs.parent {
            new = made.addChild(of: parent, at: other.children(of: parent).firstIndex(of: id), side: theirs.side) { id }
        } else {
            new = made.addFloating(at: theirs.position ?? .zero) { id }
        }
        guard new == id, made.topics[id] != nil else { return false }
        made.update([id]) { topic in
            topic.title = theirs.title
            topic.note = theirs.note
            topic.labels = theirs.labels
            topic.markers = theirs.markers
            topic.check = theirs.check
            topic.href = theirs.href
            topic.image = theirs.image
            topic.color = theirs.color
            topic.structure = theirs.structure
        }
        self = made
        return true
    }

    // MARK: Removing

    /// Take away topics with everything under them, and boundaries and
    /// relationships, named in one set. The centre stays. Making the map
    /// whole then removes the relationships to what has gone and shrinks
    /// the groups that held it.
    mutating func remove(_ ids: Set<String>) {
        let roots = roots(of: ids.subtracting([rootID]))
        if roots.contains(where: isMain) { pinMainSides() }
        var gone = Set(roots)
        for root in roots { gone.formUnion(descendants(of: root)) }
        let parents = Set(roots.compactMap { topics[$0]?.parent })
        for parent in parents {
            childOrder[parent] = childOrder[parent]?.filter { !gone.contains($0) }
        }
        floating.removeAll(where: gone.contains)
        for id in gone {
            topics[id] = nil
            childOrder[id] = nil
        }
        boundaries.removeAll { ids.contains($0.id) }
        relations.removeAll { ids.contains($0.id) }
        finish()
    }

    /// Take away topics and put their children in their places, in order:
    /// under the centre on the side the parent was, and in the place of a
    /// floating topic floating, the first where it was and each next 48
    /// below. A group that held a topic taken away holds its children.
    /// The centre stays.
    mutating func removeKeepingChildren(_ ids: Set<String>) {
        let removed = ids.filter { $0 != rootID && topics[$0] != nil }
        guard !removed.isEmpty else { return }
        if removed.contains(where: isMain) { pinMainSides() }

        /// A list with each topic taken away replaced by its children, and
        /// theirs in turn, each with the topic of the list it stands in for.
        func expanded(_ list: [String]) -> [(id: String, from: String?)] {
            var found: [(id: String, from: String?)] = []
            var stack: [(String, String?)] = list.reversed().map { ($0, nil) }
            while let (id, from) = stack.popLast() {
                if removed.contains(id) {
                    stack.append(contentsOf: (childOrder[id] ?? []).reversed().map { ($0, from ?? id) })
                } else {
                    found.append((id, from))
                }
            }
            return found
        }

        var named = Set<String>()
        for boundary in boundaries { named.formUnion(boundary.topics.filter(removed.contains)) }
        for topic in topics.values {
            if let names = topic.summary { named.formUnion(names.filter(removed.contains)) }
        }
        var replacements: [String: [String]] = [:]
        for id in named {
            replacements[id] = expanded(childOrder[id] ?? []).map(\.id).filter { topics[$0]?.summary == nil }
        }

        var parents = Set<String>()
        var floats = false
        for id in removed {
            if let parent = topics[id]?.parent {
                if !removed.contains(parent) { parents.insert(parent) }
            } else {
                floats = true
            }
        }
        let twoSided = isTwoSided
        for parent in parents {
            let list = expanded(childOrder[parent] ?? [])
            childOrder[parent] = list.map(\.id)
            for (id, from) in list {
                guard let from else { continue }
                topics[id]?.parent = parent
                topics[id]?.position = nil
                if parent == rootID, twoSided {
                    let side = topics[from]?.side
                    topics[id]?.side = side
                }
            }
        }
        if floats {
            let list = expanded(floating)
            floating = list.map(\.id)
            var count: [String: Int] = [:]
            for (id, from) in list {
                guard let from else { continue }
                let step = count[from, default: 0]
                count[from] = step + 1
                let origin = topics[from]?.position ?? .zero
                topics[id]?.parent = nil
                topics[id]?.position = Self.held(CGPoint(x: origin.x, y: origin.y + CGFloat(step) * Self.floatingStep))
            }
        }
        renameInGroups(replacements)
        for id in removed {
            topics[id] = nil
            childOrder[id] = nil
        }
        finish()
    }

    // MARK: Moving

    /// Move topics with everything under them. `ids` are first reduced to
    /// their roots, without the centre. False, with nothing changed, when
    /// there is nothing to move, when the place's parent is not there or
    /// is inside what is moved, or when a topic would lie deeper than the
    /// limit. A summary's topic moved without all it sums up is an ordinary
    /// one; moved with all of it under a parent, it is still their summary.
    /// Several keep the map's order; floating, the first is put at the point
    /// and each next 48 below.
    @discardableResult
    mutating func move(_ ids: Set<String>, to place: MapPlace) -> Bool {
        let roots = roots(of: ids.subtracting([rootID]))
        // A summary all of whose topics are moved goes with them, and so is
        // measured and kept out of the way as they are.
        var going = roots
        if case .child = place { going += summariesGoingWith(Set(roots)) }
        guard !roots.isEmpty, fits(going.map { height(of: $0) }, at: place, outside: Set(going)) else { return false }
        relocate(roots, to: place)
        finish()
        return true
    }

    /// Swap a topic with the sibling `step` places on, among those on its
    /// side for a main topic of a map. Nothing at the end of its run.
    mutating func shift(_ id: String, by step: Int) {
        guard step != 0, let topic = topics[id], topic.summary == nil, let parent = topic.parent else { return }
        let run = run(of: id)
        guard let at = run.firstIndex(of: id) else { return }
        let target = min(max(at + step, 0), run.count - 1)
        guard target != at, let place = children(of: parent).filter({ $0 != id }).firstIndex(of: run[target]) else { return }
        relocate([id], to: .child(of: parent, at: step > 0 ? place + 1 : place, side: side(of: id)))
        finish()
    }

    /// Make a topic the last child of the sibling before it in its run, and
    /// unfold that one so that it stays in sight.
    mutating func indent(_ id: String) {
        guard let topic = topics[id], topic.summary == nil, topic.parent != nil else { return }
        let run = run(of: id)
        guard let at = run.firstIndex(of: id), at > 0 else { return }
        let before = run[at - 1]
        let highest = ([id] + summariesGoingWith([id])).map { height(of: $0) }.max() ?? 0
        guard depth(of: before) + 1 + highest <= Self.depthLimit else { return }
        relocate([id], to: .child(of: before, at: nil, side: nil))
        topics[before]?.folded = false
        finish()
    }

    /// Put a topic after its parent, among its parent's siblings, and on its
    /// parent's side. A main topic, a floating topic's child and a summary's
    /// topic are not outdented.
    mutating func outdent(_ id: String) {
        guard let topic = topics[id], topic.summary == nil, let parent = topic.parent, parent != rootID,
            let above = topics[parent], let grandparent = above.parent
        else { return }
        // A summary's topic is after the last of what it sums up.
        let after = above.summary?.last ?? parent
        let at = children(of: grandparent).firstIndex(of: after).map { $0 + 1 }
        relocate([id], to: .child(of: grandparent, at: at, side: side(of: parent)))
        finish()
    }

    // MARK: Folding and fields

    /// Fold or unfold topics. Only a topic with something under it folds,
    /// and never the centre.
    mutating func setFolded(_ ids: Set<String>, _ folded: Bool) {
        for id in ids where id != rootID && topics[id] != nil {
            if folded, (childOrder[id] ?? []).isEmpty { continue }
            topics[id]?.folded = folded
        }
        finish()
    }

    /// Fold every child of the centre that has something under it.
    mutating func foldAll() {
        for id in childOrder[rootID] ?? [] where !(childOrder[id] ?? []).isEmpty {
            topics[id]?.folded = true
        }
        finish()
    }

    mutating func unfoldAll() {
        for id in topics.keys { topics[id]?.folded = false }
        finish()
    }

    /// The title of a topic, a boundary or a relationship.
    mutating func setTitle(_ id: String, _ inline: [JSONValue]) {
        if topics[id] != nil {
            topics[id]?.title = inline
        } else if let index = boundaries.firstIndex(where: { $0.id == id }) {
            boundaries[index].title = inline
        } else if let index = relations.firstIndex(where: { $0.id == id }) {
            relations[index].title = inline
        }
        finish()
    }

    /// Change topics' own fields. Where a topic hangs, what it sums up, and
    /// what the file held that this version does not use are put back if
    /// the change touched them, and each field is kept as it would read
    /// back. Ids that are not topics are passed over.
    mutating func update(_ ids: Set<String>, _ change: (inout MapTopic) -> Void) {
        for id in ids {
            guard let old = topics[id] else { continue }
            var topic = old
            change(&topic)
            topic.id = old.id
            topic.parent = old.parent
            topic.summary = old.summary
            topic.extraAttrs = old.extraAttrs
            topic.extraContent = old.extraContent
            topic.position = topic.parent == nil && id != rootID ? topic.position.map(Self.held) : nil
            if topic.href?.isEmpty == true { topic.href = nil }
            if topic.image?["type"]?.stringValue != "image" { topic.image = nil }
            var labels: [String] = []
            for label in topic.labels.map({ Self.plainText(Self.inline($0)) }) where !label.isEmpty && !labels.contains(label) {
                labels.append(label)
            }
            topic.labels = labels
            topics[id] = topic
        }
        finish()
    }

    // MARK: Helpers

    // Those that are not private are shared with `MindMapDocument+Groups.swift`.
    // They are steps of an edit, not edits: one that changes the map leaves
    // it for the edit to make whole.

    /// Whether the centre lays out its children on two sides.
    var isTwoSided: Bool {
        structure(of: rootID) == .map
    }

    /// Whether a topic, a boundary or a relationship has this id already.
    func isTaken(_ id: String) -> Bool {
        topics[id] != nil || boundaries.contains { $0.id == id } || relations.contains { $0.id == id }
    }

    /// How many levels lie under a topic: 0 for one with no children.
    func height(of id: String) -> Int {
        var deepest = 0
        var stack = [(id, 0)]
        while let (at, level) = stack.popLast() {
            deepest = max(deepest, level)
            stack.append(contentsOf: (childOrder[at] ?? []).map { ($0, level + 1) })
        }
        return deepest
    }

    /// Whether branches this high can be put at a place: its parent is
    /// there and not inside `outside`, and nothing would lie deeper than
    /// the limit.
    func fits(_ heights: [Int], at place: MapPlace, outside: Set<String>) -> Bool {
        let highest = heights.max() ?? 0
        switch place {
        case .floating:
            return highest <= Self.depthLimit
        case .child(let parent, _, _):
            guard topics[parent] != nil, !outside.contains(parent), !ancestors(of: parent).contains(where: outside.contains)
            else { return false }
            return depth(of: parent) + 1 + highest <= Self.depthLimit
        }
    }

    /// Give every main topic of a map that has no side of its own the side
    /// it is on now. A side worked out by counting turns over when a topic
    /// before it comes or goes, and an edit is not to move topics it did
    /// not touch to the other side.
    mutating func pinMainSides() {
        let sides = mainSides
        for id in children(of: rootID) where topics[id]?.side == nil {
            topics[id]?.side = sides[id]
        }
    }

    /// How every edit ends. Nothing folds the centre or a topic with
    /// nothing under it, whichever edit took the last thing out from under
    /// it, so each is unfolded here, in one place; then the map is made
    /// whole. Reading keeps `folded` as it was written, so a map read and
    /// not yet edited may still hold one.
    mutating func finish() {
        topics[rootID]?.folded = false
        for (id, topic) in topics where topic.folded && (childOrder[id] ?? []).isEmpty {
            topics[id]?.folded = false
        }
        makeWhole()
    }

    /// How many main topics are on each side.
    private func sideCounts() -> (right: Int, left: Int) {
        let sides = mainSides
        var right = 0, left = 0
        for id in children(of: rootID) {
            if sides[id] == .right { right += 1 } else if sides[id] == .left { left += 1 }
        }
        return (right, left)
    }

    /// The side with fewer main topics, and right on a tie.
    private func sideWithFewer(_ counts: (right: Int, left: Int)) -> MapSide {
        counts.right <= counts.left ? .right : .left
    }

    /// The first of the branch colours that the fewest main topics have.
    private func branchColor() -> BoardColor {
        var count: [BoardColor: Int] = [:]
        for id in children(of: rootID) {
            if let color = topics[id]?.color { count[color, default: 0] += 1 }
        }
        return Self.branchColors.min { count[$0, default: 0] < count[$1, default: 0] } ?? .blue
    }

    /// A point as it is written and read back.
    fileprivate static func held(_ point: CGPoint) -> CGPoint {
        CGPoint(x: held(Double(point.x)), y: held(Double(point.y)))
    }

    /// Put topics into a parent's children before the child `index` counts
    /// to, or last.
    private mutating func insert(_ ids: [String], under parent: String, at index: Int?) {
        var order = childOrder[parent] ?? []
        let ordinary = order.filter { topics[$0]?.summary == nil }
        var position = order.count
        // A count before the first is the first.
        if let index, !ordinary.isEmpty, index < ordinary.count,
            let before = order.firstIndex(of: ordinary[max(index, 0)]) {
            position = before
        }
        order.insert(contentsOf: ids, at: position)
        childOrder[parent] = order
        for id in ids { topics[id]?.parent = parent }
    }

    /// In every boundary and summary, put in the place of each name the
    /// names it is given.
    private mutating func renameInGroups(_ names: [String: [String]]) {
        guard !names.isEmpty else { return }
        func renamed(_ list: [String]) -> [String] {
            list.flatMap { names[$0] ?? [$0] }
        }
        for index in boundaries.indices { boundaries[index].topics = renamed(boundaries[index].topics) }
        for (id, topic) in topics {
            if let summary = topic.summary { topics[id]?.summary = renamed(summary) }
        }
    }

    /// Put topics that hang from nothing at a place: under the centre of a
    /// map all on one side, the place's, or for one topic alone the side it
    /// had in `sides`, or else the side with fewer counted without them;
    /// under another parent with no side; or floating, each 48 below the
    /// one before. Of those that come to hang from the centre, each with no
    /// colour of its own gets a branch colour; `wereMain` were under the
    /// centre before, and have not come to it.
    mutating func put(_ ids: [String], at place: MapPlace, sides: [String: MapSide], wereMain: Set<String> = []) {
        switch place {
        case .floating(let point):
            for (step, id) in ids.enumerated() {
                topics[id]?.parent = nil
                topics[id]?.side = nil
                topics[id]?.position = Self.held(CGPoint(x: point.x, y: point.y + CGFloat(step) * Self.floatingStep))
            }
            floating += ids
        case .child(let parent, let index, let side):
            // What is put down in one go lands on one side, so that a group
            // that travels with it keeps all its topics. A main topic moved
            // alone keeps its own side.
            let twoSided = parent == rootID && isTwoSided
            var batchSide: MapSide?
            if twoSided {
                batchSide = side ?? (ids.count == 1 ? sides[ids[0]] : nil) ?? sideWithFewer(sideCounts())
            }
            for id in ids {
                topics[id]?.position = nil
                if parent != rootID || topics[id]?.summary != nil {
                    topics[id]?.side = nil
                } else {
                    topics[id]?.side = twoSided ? batchSide : sides[id]
                }
            }
            insert(ids, under: parent, at: index)
            topics[parent]?.folded = false
            // A topic that comes to hang from the centre is a main topic,
            // and one with no colour of its own gets one as a new main
            // topic does, whatever the centre's shape. Each is counted
            // before the next is chosen, so several take different ones.
            // A summary's topic gets none, and a main topic only moved
            // among the others is left as it was.
            if parent == rootID {
                for id in ids where !wereMain.contains(id) && topics[id]?.color == nil && topics[id]?.summary == nil {
                    let color = branchColor()
                    topics[id]?.color = color
                }
            }
        }
    }

    /// The topics of the summaries that sum up only topics among `ids`,
    /// in their parents' order, whether or not a summary's own topic is
    /// among them. Moved or copied, these go with what they sum up.
    func summariesWhollyIn(_ ids: Set<String>) -> [String] {
        var parents: [String] = []
        var seen = Set<String>()
        for id in ids.sorted() {
            if let parent = topics[id]?.parent, seen.insert(parent).inserted { parents.append(parent) }
        }
        return parents.flatMap { parent in
            summaries(of: parent).filter { id in
                guard let names = topics[id]?.summary, !names.isEmpty else { return false }
                return names.allSatisfy(ids.contains)
            }
        }
    }

    /// Those of `summariesWhollyIn` whose own topic is not moving: the
    /// moving ones are put down with the rest.
    private func summariesGoingWith(_ moving: Set<String>) -> [String] {
        summariesWhollyIn(moving).filter { !moving.contains($0) }
    }

    /// Move branches, by the design's rule for runs. A boundary or a summary
    /// all of whose topics are moved goes with them: a boundary keeps its
    /// names, and a summary's topic is moved to their new parent with what
    /// is under it. Floating, they have no siblings to be round, and so the
    /// boundary is removed and the summary's topic stays where it was, an
    /// ordinary one. Of a group only some of whose topics are moved, each is
    /// first taken out, and once it is put down it is put back where it lies
    /// next to a topic of that one, whether one that stayed or one moved
    /// with it. Making the map whole afterwards takes in what lies between
    /// two members.
    private mutating func relocate(_ roots: [String], to place: MapPlace) {
        let moving = Set(roots)
        if case .child(rootID, _, _) = place {
            pinMainSides()
        } else if roots.contains(where: isMain) {
            pinMainSides()
        }
        var floats = false
        if case .floating = place { floats = true }
        let travelling = floats ? [] : summariesGoingWith(moving)
        // A summary's topic moved with every topic it sums up stays a summary
        // under their new parent; moved without all of them it is ordinary.
        // Asked before anything is taken from its parent.
        let keptSummaries = floats ? [] : Set(summariesWhollyIn(moving).filter(moving.contains))

        var groupsOf: [String: [MapGroup]] = [:]
        var movedMembers: [MapGroup: Set<String>] = [:]
        for index in boundaries.indices where boundaries[index].topics.contains(where: moving.contains) {
            // Left with no names, making the map whole removes it.
            if boundaries[index].topics.allSatisfy(moving.contains) {
                if floats { boundaries[index].topics = [] }
                continue
            }
            for name in boundaries[index].topics where moving.contains(name) {
                groupsOf[name, default: []].append(.boundary(index))
                movedMembers[.boundary(index), default: []].insert(name)
            }
            boundaries[index].topics.removeAll(where: moving.contains)
        }
        for (id, topic) in topics where !moving.contains(id) {
            guard let names = topic.summary, names.contains(where: moving.contains) else { continue }
            // Left with no names, making the map whole makes it ordinary.
            if names.allSatisfy(moving.contains) {
                if floats { topics[id]?.summary = [] }
                continue
            }
            for name in names where moving.contains(name) {
                groupsOf[name, default: []].append(.summary(id))
                movedMembers[.summary(id), default: []].insert(name)
            }
            topics[id]?.summary = names.filter { !moving.contains($0) }
        }

        var sides: [String: MapSide] = [:]
        let wereMain = Set(roots.filter { topics[$0]?.parent == rootID })
        var parents = Set<String>()
        for id in roots {
            guard let parent = topics[id]?.parent else { continue }
            parents.insert(parent)
            if parent == rootID, topics[id]?.summary == nil { sides[id] = topics[id]?.side }
        }
        for parent in parents {
            childOrder[parent] = childOrder[parent]?.filter { !moving.contains($0) }
        }
        floating.removeAll(where: moving.contains)
        for id in roots {
            topics[id]?.parent = nil
            if !keptSummaries.contains(id) { topics[id]?.summary = nil }
        }
        put(roots, at: place, sides: sides, wereMain: wereMain)

        guard case .child(let parent, _, _) = place else { return }
        for id in travelling {
            guard let old = topics[id]?.parent, old != parent else { continue }
            childOrder[old] = childOrder[old]?.filter { $0 != id }
            topics[id]?.parent = parent
            topics[id]?.side = nil
            childOrder[parent, default: []].append(id)
        }

        guard !groupsOf.isEmpty else { return }
        let mainSides = parent == rootID ? self.mainSides : [:]
        var before: [String: String] = [:]
        var after: [String: String] = [:]
        var last: [MapSide?: String] = [:]
        for id in children(of: parent) {
            let side = mainSides[id]
            if let previous = last[side] {
                before[id] = previous
                after[previous] = id
            }
            last[side] = id
        }
        // Each group's members are those it kept and those moved out of it,
        // worked out once and not once for each topic put back.
        var members: [MapGroup: Set<String>] = [:]
        for (group, moved) in movedMembers {
            switch group {
            case .boundary(let index): members[group] = moved.union(boundaries[index].topics)
            case .summary(let topic): members[group] = moved.union(topics[topic]?.summary ?? [])
            }
        }
        for id in roots {
            for group in groupsOf[id] ?? [] {
                let beside = [before[id], after[id]].compactMap { $0 }
                guard let held = members[group], beside.contains(where: held.contains) else { continue }
                switch group {
                case .boundary(let index): boundaries[index].topics.append(id)
                case .summary(let topic): topics[topic]?.summary?.append(id)
                }
            }
        }
    }
}
