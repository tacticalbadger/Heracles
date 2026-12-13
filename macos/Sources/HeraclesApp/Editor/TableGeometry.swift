import Foundation

/// How wide a table's columns are. Plain arithmetic, with no view in it.
enum TableGeometry {
    /// The narrowest and the widest a column that sizes itself asks for.
    /// Past the widest, its text wraps.
    static let minimum: CGFloat = 80
    static let maximum: CGFloat = 320
    /// The narrowest a column can be dragged to.
    static let leastStored: CGFloat = 40

    /// The width of each column, in whole points.
    ///
    /// A column with a stored width has it. Each of the others asks for
    /// what its longest cell needs on one line (`natural`), held between
    /// the minimum and the maximum, and they share out in proportion any
    /// room that is left of `available`. A table that needs more than the
    /// room there is keeps its widths, and is wider than the room.
    ///
    /// There are as many columns as `natural` has entries.
    static func columnWidths(stored: [Double?], natural: [CGFloat], available: CGFloat) -> [CGFloat] {
        var sizesItself: [Int] = []
        var widths: [CGFloat] = natural.enumerated().map { index, natural in
            if index < stored.count, let stored = stored[index] { return max(CGFloat(stored), leastStored).rounded() }
            sizesItself.append(index)
            return min(max(natural, minimum), maximum).rounded()
        }
        let left = available.rounded(.down) - widths.reduce(0, +)
        guard left > 0, let last = sizesItself.last else { return widths }
        let asked = sizesItself.reduce(0) { $0 + widths[$1] }
        var given: CGFloat = 0
        for index in sizesItself {
            // The last takes what rounding left over, so they add up.
            let share = index == last ? left - given : (left * widths[index] / asked).rounded(.down)
            widths[index] += share
            given += share
        }
        return widths
    }
}
