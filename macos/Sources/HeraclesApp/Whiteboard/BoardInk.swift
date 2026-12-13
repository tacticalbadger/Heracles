import CoreGraphics
import Foundation

/// A stroke of the pen: thinning the points a drag gives, and the line
/// drawn through what is left.
enum BoardInk {
    /// Fewer points that draw the same line, to within `tolerance`: the
    /// method of Ramer, Douglas and Peucker. The two ends are always kept.
    static func thinned(_ points: [CGPoint], tolerance: CGFloat = 0.75) -> [CGPoint] {
        guard points.count > 2 else { return points }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        // A list of spans still to look at, not a function calling itself:
        // a stroke can be thousands of points long.
        var spans = [(0, points.count - 1)]
        while let (first, last) = spans.popLast() {
            guard last > first + 1 else { continue }
            var farthest = first
            var distance: CGFloat = -1
            for index in (first + 1)..<last {
                let away = BoardGeometry.distance(from: points[index], toSegment: points[first], points[last])
                if away > distance {
                    distance = away
                    farthest = index
                }
            }
            if distance > tolerance {
                keep[farthest] = true
                spans.append((first, farthest))
                spans.append((farthest, last))
            }
        }
        return zip(points, keep).filter(\.1).map(\.0)
    }

    /// A smooth line from the first point to the last: each point but the
    /// ends pulls the line toward it, and the line passes through the
    /// middle of each stretch between two points.
    static func path(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first, let last = points.last else { return path }
        guard points.count > 1 else {
            // One point is a dot.
            path.addEllipse(in: CGRect(x: first.x - 0.5, y: first.y - 0.5, width: 1, height: 1))
            return path
        }
        path.move(to: first)
        if points.count > 2 {
            for index in 1..<(points.count - 1) {
                let next = points[index + 1]
                let middle = CGPoint(x: (points[index].x + next.x) / 2, y: (points[index].y + next.y) / 2)
                path.addQuadCurve(to: middle, control: points[index])
            }
        }
        path.addLine(to: last)
        return path
    }
}
