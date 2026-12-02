import Foundation

/// Where a pane or a tab held over a pane would land, from where the
/// pointer is in it. Plain arithmetic, apart from any view.
///
/// The outer three tenths of a pane on each side lead to that side, and the
/// middle leads into the pane. Where the pane's edge is also the edge of a
/// group of panes, a band along that edge leads to the side of the group:
/// one band for each group, the outermost nearest the edge.
enum PaneDropZones {
    /// How much of a pane's width or height leads to each side.
    static let edgeShare: CGFloat = 0.3
    /// How deep a group's band is, in points, where there is room.
    static let groupBand: CGFloat = 24

    /// `point` is measured from the pane's top left. `groups` answers
    /// `PaneTree.groups(around:on:)` for this pane.
    static func place(
        at point: CGPoint, in size: CGSize, leafID: String, groups: (SplitTarget) -> [String]
    ) -> PaneDropPlace {
        guard size.width > 0, size.height > 0 else { return .tabs(leafID: leafID, index: nil) }
        let across = size.width * edgeShare
        let down = size.height * edgeShare
        // Each side, how far in from it the point is, and how deep its edge is.
        let edges: [(side: SplitTarget, distance: CGFloat, depth: CGFloat)] = [
            (.left, point.x, across), (.right, size.width - point.x, across),
            (.up, point.y, down), (.down, size.height - point.y, down),
        ]
        // In a corner, the side the point is nearest as a share of its edge.
        let nearest = edges.filter { $0.distance < $0.depth }.min { $0.distance / $0.depth < $1.distance / $1.depth }
        guard let nearest else { return .tabs(leafID: leafID, index: nil) }

        let outermostFirst = Array(groups(nearest.side).dropFirst().reversed())
        if !outermostFirst.isEmpty {
            // The bands together never take more than half the edge, so the
            // pane's own side can always be reached.
            let band = min(groupBand, nearest.depth / CGFloat(2 * outermostFirst.count))
            let index = Int(max(nearest.distance, 0) / band)
            if index < outermostFirst.count {
                return .beside(nodeID: outermostFirst[index], side: nearest.side)
            }
        }
        return .beside(nodeID: leafID, side: nearest.side)
    }

    /// The part of a pane or a split to tint for a place: the half that
    /// would be taken, or all of a pane something would join. `nil` when
    /// the place is somewhere else.
    static func tint(for place: PaneDropPlace?, on nodeID: String, in size: CGSize) -> CGRect? {
        switch place {
        case .tabs(let leafID, _) where leafID == nodeID:
            return CGRect(origin: .zero, size: size)
        case .beside(let besideID, let side) where besideID == nodeID:
            switch side {
            case .left: return CGRect(x: 0, y: 0, width: size.width / 2, height: size.height)
            case .right: return CGRect(x: size.width / 2, y: 0, width: size.width / 2, height: size.height)
            case .up: return CGRect(x: 0, y: 0, width: size.width, height: size.height / 2)
            case .down: return CGRect(x: 0, y: size.height / 2, width: size.width, height: size.height / 2)
            }
        default:
            return nil
        }
    }
}
