public enum GridDirection: Equatable, Sendable {
    case up, down, left, right
}

public enum GridNavigation {
    /// The number of columns at least `minimum` wide that fit in `width`.
    public static func columnCount(width: Double, minimum: Double, spacing: Double) -> Int {
        max(1, Int((width + spacing) / (minimum + spacing)))
    }

    /// The index reached by moving from `index` in a grid filled row by row.
    /// Left and right continue onto the adjacent row. Moves past an edge stay put.
    public static func destination(
        from index: Int, direction: GridDirection, columns: Int, count: Int
    ) -> Int {
        switch direction {
        case .left: return max(index - 1, 0)
        case .right: return min(index + 1, count - 1)
        case .up: return index >= columns ? index - columns : index
        case .down:
            let isLastRow = index / columns == (count - 1) / columns
            // The last row may be short, so fall back to its last item.
            return isLastRow ? index : min(index + columns, count - 1)
        }
    }
}
