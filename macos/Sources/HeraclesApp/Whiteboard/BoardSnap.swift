import CoreGraphics
import Foundation

/// A line drawn while something is moved, to show what it caught on.
struct BoardGuide: Equatable, Sendable {
    /// True for a line that runs up and down, at an x.
    var isVertical: Bool
    var position: CGFloat
    /// Its two ends, along the other axis.
    var from: CGFloat
    var to: CGFloat
}

/// Snapping, as arithmetic. The edges and the middle of what is moved catch
/// on the edges and middles of other things, when they come within reach.
enum BoardSnap {
    private static func stops(_ rect: CGRect, vertical: Bool) -> [CGFloat] {
        vertical ? [rect.minX, rect.midX, rect.maxX] : [rect.minY, rect.midY, rect.maxY]
    }

    /// How far to shift a rectangle that is being moved so that it lines up
    /// with the nearest thing in reach, each way, and the lines to show.
    static func move(_ moving: CGRect, among others: [CGRect], reach: CGFloat) -> (offset: CGSize, guides: [BoardGuide]) {
        func nearest(vertical: Bool) -> (shift: CGFloat, position: CGFloat, other: CGRect)? {
            var best: (shift: CGFloat, position: CGFloat, other: CGRect)?
            for other in others {
                for target in stops(other, vertical: vertical) {
                    for own in stops(moving, vertical: vertical) {
                        let shift = target - own
                        if abs(shift) <= reach, abs(shift) < abs(best?.shift ?? .infinity) { best = (shift, target, other) }
                    }
                }
            }
            return best
        }
        let across = nearest(vertical: true)
        let down = nearest(vertical: false)
        let offset = CGSize(width: across?.shift ?? 0, height: down?.shift ?? 0)
        let landed = moving.offsetBy(dx: offset.width, dy: offset.height)
        var guides: [BoardGuide] = []
        if let across {
            guides.append(BoardGuide(
                isVertical: true, position: across.position, from: min(landed.minY, across.other.minY),
                to: max(landed.maxY, across.other.maxY)))
        }
        if let down {
            guides.append(BoardGuide(
                isVertical: false, position: down.position, from: min(landed.minX, down.other.minX),
                to: max(landed.maxX, down.other.maxX)))
        }
        return (offset, guides)
    }

    /// Where one edge that is being dragged lands. `vertical` is true for an
    /// edge that runs up and down, whose place is an x.
    static func edge(_ value: CGFloat, vertical: Bool, among others: [CGRect], reach: CGFloat) -> (value: CGFloat, guide: BoardGuide?) {
        var best: (value: CGFloat, guide: BoardGuide)?
        for other in others {
            for target in stops(other, vertical: vertical) where abs(target - value) <= reach {
                if abs(target - value) < abs((best?.value ?? .infinity) - value) {
                    let guide = BoardGuide(
                        isVertical: vertical, position: target, from: vertical ? other.minY : other.minX,
                        to: vertical ? other.maxY : other.maxX)
                    best = (target, guide)
                }
            }
        }
        return (best?.value ?? value, best?.guide)
    }
}
