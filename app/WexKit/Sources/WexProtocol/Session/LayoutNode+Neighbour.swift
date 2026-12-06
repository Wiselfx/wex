extension LayoutNode {
    /// The pane `direction` of `block`, as the server's `session.focus_direction` picks it:
    /// the smallest gap, then one that overlaps the block across the direction, then the
    /// nearest center. Nil at the window's edge.
    public func neighbour(of block: BlockID, toward direction: FocusDirection) -> BlockID? {
        let rects = blockRects
        guard let from = rects.first(where: { $0.block == block })?.rect else { return nil }
        let horizontal = direction == .left || direction == .right
        func across(_ r: LayoutRect) -> (Double, Double) {
            horizontal ? (r.y, r.y + r.height) : (r.x, r.x + r.width)
        }
        let (c0, c1) = across(from)
        let epsilon = 1e-9
        var best: (block: BlockID, key: (Double, Double, Double))?
        for pane in rects where pane.block != block {
            let r = pane.rect
            let gap = switch direction {
            case .left: from.x - (r.x + r.width)
            case .right: r.x - (from.x + from.width)
            case .up: from.y - (r.y + r.height)
            case .down: r.y - (from.y + from.height)
            }
            guard gap > -epsilon else { continue }
            let (r0, r1) = across(r)
            let overlaps = r0 < c1 - epsilon && r1 > c0 + epsilon
            let key = (max(gap, 0), overlaps ? 0.0 : 1.0, abs((r0 + r1) / 2 - (c0 + c1) / 2))
            if best == nil || key < best!.key { best = (pane.block, key) }
        }
        return best?.block
    }
}
