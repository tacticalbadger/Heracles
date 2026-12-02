import Foundation

/// How a split lays out its panes: side by side, or one above another.
public enum SplitAxis: String, Codable, Sendable {
    case horizontal
    case vertical
}

/// Which side of a pane a new pane appears on.
public enum SplitTarget: Sendable {
    case right, down, left, up

    var axis: SplitAxis { self == .right || self == .left ? .horizontal : .vertical }
    var comesAfter: Bool { self == .right || self == .down }
}

/// What is picked up to be put somewhere else: one tab, or a pane with every
/// tab in it.
public enum PaneDrag: Equatable, Sendable {
    case tab(leafID: String, noteID: String)
    case pane(leafID: String)

    /// The pane it is dragged from.
    public var leafID: String {
        switch self {
        case .tab(let leafID, _), .pane(let leafID): leafID
        }
    }

    private static let panePrefix = "heracles-pane:"

    /// A drag is carried as text, as a tab always was (see `TabDrag`).
    public init?(text: String) {
        if let tab = TabDrag(text: text) {
            self = .tab(leafID: tab.leafID, noteID: tab.noteID)
        } else if text.hasPrefix(Self.panePrefix), text.count > Self.panePrefix.count {
            self = .pane(leafID: String(text.dropFirst(Self.panePrefix.count)))
        } else {
            return nil
        }
    }

    public var text: String {
        switch self {
        case .tab(let leafID, let noteID): TabDrag(leafID: leafID, noteID: noteID).text
        case .pane(let leafID): Self.panePrefix + leafID
        }
    }
}

/// Where something dragged would land.
public enum PaneDropPlace: Equatable, Sendable {
    /// Among a pane's tabs: at a place in the row, or at its end.
    case tabs(leafID: String, index: Int?)
    /// In a pane of its own on one side of a pane, or of a split and so of
    /// every pane in it.
    case beside(nodeID: String, side: SplitTarget)
}

/// One pane: an ordered row of tabs, each a note, with one showing.
public struct PaneLeaf: Identifiable, Equatable, Codable, Sendable {
    public var id: String
    public var tabs: [String]
    public var activeTab: String?

    init(tabs: [String] = [], activeTab: String? = nil) {
        id = UUID().uuidString
        self.tabs = tabs
        self.activeTab = activeTab
    }

    /// Remove a tab. If it was showing, the tab that slides into its place
    /// shows next, or the one before it at the end of the row.
    mutating func close(_ noteID: String) {
        guard let index = tabs.firstIndex(of: noteID) else { return }
        tabs.remove(at: index)
        if activeTab == noteID {
            activeTab = index < tabs.count ? tabs[index] : tabs.last
        }
    }
}

/// Panes sharing a space, each with a share of it.
public struct PaneSplit: Identifiable, Equatable, Codable, Sendable {
    public var id: String
    public var axis: SplitAxis
    public var children: [PaneNode]
    /// Each child's share of the space. They add up to 1.
    public var ratios: [Double]
}

extension PaneSplit {
    static let dividerThickness: CGFloat = 5
    /// No pane is dragged smaller than this share of its split, while the
    /// two panes beside the divider have room for it.
    static let smallestShare = 0.12

    /// The shares after the divider that follows child `index` is dragged
    /// by `moved`, a share of the split. The two panes beside it trade
    /// room, and the rest keep theirs. Where the two have little between
    /// them, as in a row of many, the least is a quarter of what they have.
    static func resized(_ ratios: [Double], divider index: Int, by moved: Double) -> [Double] {
        guard index >= 0, index + 1 < ratios.count else { return ratios }
        let pair = ratios[index] + ratios[index + 1]
        let least = min(smallestShare, pair / 4)
        var ratios = ratios
        ratios[index] = min(max(ratios[index] + moved, least), pair - least)
        ratios[index + 1] = pair - ratios[index]
        return ratios
    }
}

public indirect enum PaneNode: Identifiable, Equatable, Codable, Sendable {
    case leaf(PaneLeaf)
    case split(PaneSplit)

    public var id: String {
        switch self {
        case .leaf(let leaf): leaf.id
        case .split(let split): split.id
        }
    }
}

/// One window's panes. A value: every change makes a new tree, which is what
/// lets a window save its layout and compare it.
public struct PaneTree: Equatable, Codable, Sendable {
    public private(set) var root: PaneNode
    /// The pane the next note opens in.
    public private(set) var focusedLeafID: String

    public init() {
        let leaf = PaneLeaf()
        root = .leaf(leaf)
        focusedLeafID = leaf.id
    }

    public var leaves: [PaneLeaf] { Self.leaves(of: root) }

    public func leaf(_ id: String) -> PaneLeaf? { leaves.first { $0.id == id } }

    /// The note showing in the focused pane.
    public var activeNoteID: String? { leaf(focusedLeafID)?.activeTab }

    private static func leaves(of node: PaneNode) -> [PaneLeaf] {
        switch node {
        case .leaf(let leaf): [leaf]
        case .split(let split): split.children.flatMap(leaves)
        }
    }

    // MARK: Changes

    public mutating func focus(_ leafID: String) {
        if leaf(leafID) != nil { focusedLeafID = leafID }
    }

    /// Show a note in a pane, adding a tab for it if it has none there.
    public mutating func open(_ noteID: String, in leafID: String? = nil) {
        let target = leafID.flatMap { leaf($0)?.id } ?? focusedLeafID
        update(target) { leaf in
            if !leaf.tabs.contains(noteID) { leaf.tabs.append(noteID) }
            leaf.activeTab = noteID
        }
        focusedLeafID = target
    }

    public mutating func activate(_ noteID: String, in leafID: String) {
        guard leaf(leafID)?.tabs.contains(noteID) == true else { return }
        update(leafID) { $0.activeTab = noteID }
        focusedLeafID = leafID
    }

    /// Close a tab. A pane left with no tabs closes too, unless it is the
    /// only one.
    public mutating func closeTab(_ noteID: String, in leafID: String) {
        update(leafID) { $0.close(noteID) }
        if leaf(leafID)?.tabs.isEmpty == true, leaves.count > 1 {
            closeLeaf(leafID)
        }
    }

    /// Put a new pane beside an existing one, and focus it. Returns its id.
    @discardableResult
    public mutating func split(_ leafID: String, _ target: SplitTarget, opening noteID: String?) -> String {
        let added = PaneLeaf(tabs: noteID.map { [$0] } ?? [], activeTab: noteID)
        root = Self.replacing(leafID, in: root) { existing in
            let children: [PaneNode] = target.comesAfter ? [.leaf(existing), .leaf(added)] : [.leaf(added), .leaf(existing)]
            return .split(PaneSplit(id: UUID().uuidString, axis: target.axis, children: children, ratios: [0.5, 0.5]))
        }
        if leaf(added.id) != nil { focusedLeafID = added.id }
        return added.id
    }

    /// Close a pane. The others take up its space. The last pane is emptied
    /// in place, since a window always has one.
    public mutating func closeLeaf(_ leafID: String) {
        root = Self.pruning(root) { $0.id == leafID ? nil : $0 } ?? .leaf(PaneLeaf())
        repairFocus()
    }

    public mutating func setRatios(_ splitID: String, _ ratios: [Double]) {
        func apply(_ node: PaneNode) -> PaneNode {
            guard case .split(var split) = node else { return node }
            if split.id == splitID, split.ratios.count == ratios.count {
                split.ratios = ratios
            } else {
                split.children = split.children.map(apply)
            }
            return .split(split)
        }
        root = apply(root)
    }

    /// Take notes that no longer exist out of every pane. A pane this
    /// empties is closed.
    public mutating func remove(notes: Set<String>) {
        root = Self.pruning(root) { leaf in
            guard leaf.tabs.contains(where: notes.contains) else { return leaf }
            var leaf = leaf
            for note in leaf.tabs where notes.contains(note) { leaf.close(note) }
            return leaf.tabs.isEmpty ? nil : leaf
        } ?? .leaf(PaneLeaf())
        repairFocus()
    }

    /// Keep only tabs for notes in `notes`. For a layout restored from an
    /// earlier session, whose notes may have gone since.
    public mutating func keep(notes: Set<String>) {
        remove(notes: Set(leaves.flatMap(\.tabs)).subtracting(notes))
    }

    /// Move a tab to a place in its own pane or another. Out-of-range places
    /// mean the end.
    public mutating func moveTab(_ noteID: String, from sourceID: String, to destinationID: String, at index: Int) {
        guard leaf(sourceID)?.tabs.contains(noteID) == true, leaf(destinationID) != nil else { return }
        if sourceID != destinationID {
            update(sourceID) { $0.close(noteID) }
        }
        update(destinationID) { leaf in
            leaf.tabs.removeAll { $0 == noteID }
            leaf.tabs.insert(noteID, at: (0...leaf.tabs.count).contains(index) ? index : leaf.tabs.count)
            leaf.activeTab = noteID
        }
        if sourceID != destinationID, leaf(sourceID)?.tabs.isEmpty == true {
            closeLeaf(sourceID)
        }
        focus(destinationID)
    }

    // MARK: Dragging

    /// Whether something dragged may be let go at a place: whether that
    /// can be done, and would leave the panes arranged any differently.
    public func accepts(_ drag: PaneDrag, at place: PaneDropPlace) -> Bool {
        dropped(drag, at: place) != nil
    }

    /// Put a tab or a pane where it was let go, and focus it. Returns
    /// whether anything was done.
    @discardableResult
    public mutating func drop(_ drag: PaneDrag, at place: PaneDropPlace) -> Bool {
        guard let next = dropped(drag, at: place) else { return false }
        self = next
        return true
    }

    /// The pane's own id, then the id of each split whose edge on that
    /// side is the pane's edge too and which would hold something put
    /// beside it there as a whole: the nearest first, the outermost last.
    /// A split that runs along that side is passed over, since beside it
    /// is only the end of its own row.
    public func groups(around leafID: String, on side: SplitTarget) -> [String] {
        guard let path = Self.path(to: leafID, in: root), case .leaf = path.last else { return [] }
        var ids = [leafID]
        var inner = leafID
        for ancestor in path.dropLast().reversed() {
            guard case .split(let split) = ancestor else { break }
            if split.axis == side.axis {
                // Only the pane at that end of the row reaches the row's edge.
                let end = side.comesAfter ? split.children.last : split.children.first
                guard end?.id == inner else { break }
            } else {
                ids.append(split.id)
            }
            inner = split.id
        }
        return ids
    }

    /// The tree after a drop, or `nil` if the drop cannot be done or would
    /// change nothing.
    private func dropped(_ drag: PaneDrag, at place: PaneDropPlace) -> PaneTree? {
        var next = self
        switch (drag, place) {
        case (.tab(let source, let note), .tabs(let destination, let index)):
            next.moveTab(note, from: source, to: destination, at: index ?? .max)

        case (.tab(let source, let note), .beside(let nodeID, let side)):
            guard leaf(source)?.tabs.contains(note) == true, Self.path(to: nodeID, in: root) != nil else { return nil }
            let added = PaneLeaf(tabs: [note], activeTab: note)
            next.root = Self.inserting(.leaf(added), beside: nodeID, side, in: root)
            next.update(source) { $0.close(note) }
            if next.leaf(source)?.tabs.isEmpty == true { next.closeLeaf(source) }
            next.focus(added.id)

        case (.pane(let source), .tabs(let destination, let index)):
            guard source != destination, let moved = leaf(source), leaf(destination) != nil else { return nil }
            next.update(destination) { leaf in
                leaf.tabs.removeAll(where: moved.tabs.contains)
                leaf.tabs.insert(contentsOf: moved.tabs, at: min(max(index ?? leaf.tabs.count, 0), leaf.tabs.count))
                if let showing = moved.activeTab {
                    leaf.activeTab = showing
                } else if leaf.activeTab.map(leaf.tabs.contains) != true {
                    leaf.activeTab = leaf.tabs.last
                }
            }
            next.closeLeaf(source)
            next.focus(destination)

        case (.pane(let source), .beside(let nodeID, let side)):
            guard var moved = leaf(source), Self.path(to: nodeID, in: root) != nil else { return nil }
            // It goes in under another name before it is taken out, so that
            // what it is put beside is still there to be found: a split it
            // is the second pane of is gone the moment it leaves.
            moved.id = UUID().uuidString
            next.root = Self.inserting(.leaf(moved), beside: nodeID, side, in: root)
            next.root = Self.pruning(next.root) { $0.id == source ? nil : $0 } ?? .leaf(PaneLeaf())
            next.root = Self.replacing(moved.id, in: next.root) { leaf in
                var leaf = leaf
                leaf.id = source
                return .leaf(leaf)
            }
            next.focusedLeafID = source
            // Moved along the row it was in, it changes places and nothing
            // changes size.
            if let before = Self.parent(of: source, in: root), let after = Self.parent(of: source, in: next.root),
                before.id == after.id
            {
                let had = Dictionary(zip(before.children.map(\.id), Self.shares(of: before))) { first, _ in first }
                let shares = after.children.compactMap { had[$0.id] }
                if shares.count == after.children.count { next.setRatios(after.id, shares) }
            }
        }
        return Arrangement(next.root) == Arrangement(root) ? nil : next
    }

    /// What is where, leaving out how much room each pane has and what the
    /// panes and splits are called. Two trees arranged the same look the
    /// same but for where their dividers are.
    private indirect enum Arrangement: Equatable {
        case pane(tabs: [String], showing: String?)
        case split(SplitAxis, [Arrangement])

        init(_ node: PaneNode) {
            switch node {
            case .leaf(let leaf): self = .pane(tabs: leaf.tabs, showing: leaf.activeTab)
            case .split(let split): self = .split(split.axis, split.children.map(Arrangement.init))
            }
        }
    }

    // MARK: Helpers

    /// The nodes from the root down to the one with this id.
    private static func path(to id: String, in node: PaneNode) -> [PaneNode]? {
        if node.id == id { return [node] }
        guard case .split(let split) = node else { return nil }
        for child in split.children {
            if let rest = path(to: id, in: child) { return [node] + rest }
        }
        return nil
    }

    /// The split a pane or a split is directly in.
    private static func parent(of id: String, in root: PaneNode) -> PaneSplit? {
        guard let path = path(to: id, in: root), path.count > 1, case .split(let split) = path[path.count - 2] else {
            return nil
        }
        return split
    }

    /// Put a pane on one side of a pane or a split. In a row that runs the
    /// way it is put, it is one more in the row. Anywhere else, the two
    /// make a split of their own, in halves.
    private static func inserting(_ added: PaneNode, beside nodeID: String, _ side: SplitTarget, in node: PaneNode) -> PaneNode {
        if node.id == nodeID {
            // A row asked to take one at its end: an even share of it.
            if case .split(var split) = node, split.axis == side.axis {
                let share = 1 / Double(split.children.count + 1)
                let end = side.comesAfter ? split.children.count : 0
                split.ratios = shares(of: split).map { $0 * (1 - share) }
                split.children.insert(added, at: end)
                split.ratios.insert(share, at: end)
                return .split(split)
            }
            let children = side.comesAfter ? [node, added] : [added, node]
            return .split(PaneSplit(id: UUID().uuidString, axis: side.axis, children: children, ratios: [0.5, 0.5]))
        }
        guard case .split(var split) = node else { return node }
        if split.axis == side.axis, let index = split.children.firstIndex(where: { $0.id == nodeID }) {
            // Beside one of a row: next to it, with half of its room.
            var ratios = shares(of: split)
            let half = ratios[index] / 2
            let place = side.comesAfter ? index + 1 : index
            ratios[index] = half
            ratios.insert(half, at: place)
            split.children.insert(added, at: place)
            split.ratios = ratios
            return .split(split)
        }
        split.children = split.children.map { inserting(added, beside: nodeID, side, in: $0) }
        return .split(split)
    }

    /// A split's shares, one for each child whatever was stored.
    private static func shares(of split: PaneSplit) -> [Double] {
        split.ratios.count == split.children.count
            ? split.ratios : Array(repeating: 1 / Double(max(split.children.count, 1)), count: split.children.count)
    }

    private mutating func update(_ leafID: String, _ change: (inout PaneLeaf) -> Void) {
        root = Self.replacing(leafID, in: root) { leaf in
            var leaf = leaf
            change(&leaf)
            return .leaf(leaf)
        }
    }

    private mutating func repairFocus() {
        if leaf(focusedLeafID) == nil, let first = leaves.first {
            focusedLeafID = first.id
        }
    }

    private static func replacing(_ leafID: String, in node: PaneNode, with make: (PaneLeaf) -> PaneNode) -> PaneNode {
        switch node {
        case .leaf(let leaf):
            return leaf.id == leafID ? make(leaf) : node
        case .split(var split):
            split.children = split.children.map { replacing(leafID, in: $0, with: make) }
            return .split(split)
        }
    }

    /// Rebuild the tree, letting `keep` change or drop each leaf. A split
    /// left with one child is replaced by it, and one left with none goes.
    private static func pruning(_ node: PaneNode, keep: (PaneLeaf) -> PaneLeaf?) -> PaneNode? {
        switch node {
        case .leaf(let leaf):
            return keep(leaf).map(PaneNode.leaf)
        case .split(var split):
            var children: [PaneNode] = []
            var ratios: [Double] = []
            for (index, child) in split.children.enumerated() {
                guard let kept = pruning(child, keep: keep) else { continue }
                children.append(kept)
                ratios.append(index < split.ratios.count ? split.ratios[index] : 1 / Double(split.children.count))
            }
            guard children.count > 1 else { return children.first }
            let total = ratios.reduce(0, +)
            split.children = children
            split.ratios = ratios.map { total > 0 ? $0 / total : 1 / Double(children.count) }
            return .split(split)
        }
    }
}
