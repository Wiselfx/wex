/// A window's panes and dividers laid out in an area of points, with a gap between panes.
public struct LayoutGeometry: Hashable, Sendable {
    /// Each block's frame, in layout order.
    public private(set) var panes: [PaneRect] = []
    public private(set) var dividers: [LayoutDivider] = []

    /// `ratios` replaces split ratios by split ID, for a divider being dragged.
    public init(_ node: LayoutNode, width: Double, height: Double, gap: Double, ratios: [SplitID: Double] = [:]) {
        place(node, in: LayoutRect(x: 0, y: 0, width: width, height: height), gap: gap, ratios: ratios)
    }

    private mutating func place(_ node: LayoutNode, in area: LayoutRect, gap: Double, ratios: [SplitID: Double]) {
        switch node.content {
        case .block(let block):
            panes.append(PaneRect(block: block, rect: area))
        case .split(let split):
            let ratio = ratios[split.id] ?? split.ratio
            let before, bar, after: LayoutRect
            switch split.direction {
            case .horizontal:
                let length = max(area.width - gap, 0)
                let first = (length * ratio).rounded()
                before = LayoutRect(x: area.x, y: area.y, width: first, height: area.height)
                bar = LayoutRect(x: area.x + first, y: area.y, width: gap, height: area.height)
                after = LayoutRect(x: area.x + first + gap, y: area.y, width: length - first, height: area.height)
            case .vertical:
                let length = max(area.height - gap, 0)
                let first = (length * ratio).rounded()
                before = LayoutRect(x: area.x, y: area.y, width: area.width, height: first)
                bar = LayoutRect(x: area.x, y: area.y + first, width: area.width, height: gap)
                after = LayoutRect(x: area.x, y: area.y + first + gap, width: area.width, height: length - first)
            }
            place(split.before, in: before, gap: gap, ratios: ratios)
            place(split.after, in: after, gap: gap, ratios: ratios)
            if let last = split.before.blocks.last, let first = split.after.blocks.first {
                dividers.append(LayoutDivider(
                    split: split.id, direction: split.direction, area: area, bar: bar,
                    ratio: ratio, beforeBlock: last, afterBlock: first
                ))
            }
        }
    }
}
