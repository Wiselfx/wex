/// The draggable edge between the two parts of a split, in points.
public struct LayoutDivider: Hashable, Sendable, Identifiable {
    public var split: SplitID
    public var direction: SplitDirection
    /// The whole split's area.
    public var area: LayoutRect
    /// The gap between the parts.
    public var bar: LayoutRect
    public var ratio: Double
    /// The `before` block nearest the divider and the `after` block nearest it; together
    /// they name the split to `session.resize_pane`.
    public var beforeBlock: BlockID
    public var afterBlock: BlockID

    public var id: SplitID { split }

    public init(
        split: SplitID, direction: SplitDirection, area: LayoutRect, bar: LayoutRect,
        ratio: Double, beforeBlock: BlockID, afterBlock: BlockID
    ) {
        self.split = split
        self.direction = direction
        self.area = area
        self.bar = bar
        self.ratio = ratio
        self.beforeBlock = beforeBlock
        self.afterBlock = afterBlock
    }

    /// The ratio that puts the divider's center at `position` (points along the split's
    /// axis), keeping each part at least `minimum` points long.
    public func ratio(at position: Double, gap: Double, minimum: Double) -> Double {
        let start = direction == .horizontal ? area.x : area.y
        let length = (direction == .horizontal ? area.width : area.height) - gap
        guard length > 0 else { return ratio }
        let low = min(0.5, max(0.01, minimum / length))
        return min(max((position - start - gap / 2) / length, low), 1 - low)
    }
}
