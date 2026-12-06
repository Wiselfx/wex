import Testing
@testable import WexProtocol

@Suite("Pane frames, dividers and neighbours")
struct LayoutGeometryTests {
    let a = BlockID("block:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e01")!
    let b = BlockID("block:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e02")!
    let c = BlockID("block:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e03")!
    let outer = SplitID("split:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e04")!
    let inner = SplitID("split:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e05")!

    /// `a` on the left half; `b` above `c` on the right.
    var layout: LayoutNode {
        let leaf = { (id: BlockID, rect: LayoutRect) in LayoutNode(rect: rect, content: .block(id)) }
        return LayoutNode(rect: .full, content: .split(LayoutSplit(
            id: outer, direction: .horizontal, ratio: 0.5,
            before: leaf(a, LayoutRect(x: 0, y: 0, width: 0.5, height: 1)),
            after: LayoutNode(rect: LayoutRect(x: 0.5, y: 0, width: 0.5, height: 1), content: .split(LayoutSplit(
                id: inner, direction: .vertical, ratio: 0.5,
                before: leaf(b, LayoutRect(x: 0.5, y: 0, width: 0.5, height: 0.5)),
                after: leaf(c, LayoutRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5))
            )))
        )))
    }

    @Test func framesLeaveGapsBetweenPanes() {
        let geometry = LayoutGeometry(layout, width: 1006, height: 806, gap: 6)
        #expect(geometry.panes.map(\.block) == [a, b, c])
        #expect(geometry.panes[0].rect == LayoutRect(x: 0, y: 0, width: 500, height: 806))
        #expect(geometry.panes[1].rect == LayoutRect(x: 506, y: 0, width: 500, height: 400))
        #expect(geometry.panes[2].rect == LayoutRect(x: 506, y: 406, width: 500, height: 400))
        #expect(geometry.dividers.map(\.split) == [inner, outer])
        let divider = geometry.dividers[1]
        #expect(divider.bar == LayoutRect(x: 500, y: 0, width: 6, height: 806))
        #expect(divider.beforeBlock == a && divider.afterBlock == b)
    }

    @Test func draggedRatioOverridesTheLayout() {
        let geometry = LayoutGeometry(layout, width: 1006, height: 806, gap: 6, ratios: [outer: 0.25])
        #expect(geometry.panes[0].rect.width == 250)
        let divider = geometry.dividers[1]
        #expect(divider.ratio(at: 503, gap: 6, minimum: 100) == 0.5)
        #expect(divider.ratio(at: 0, gap: 6, minimum: 100) == 0.1)
        #expect(divider.ratio(at: 2000, gap: 6, minimum: 100) == 0.9)
    }

    @Test func neighboursFollowTheServerRule() {
        #expect(layout.neighbour(of: a, toward: .right) == b)
        #expect(layout.neighbour(of: c, toward: .left) == a)
        #expect(layout.neighbour(of: b, toward: .down) == c)
        #expect(layout.neighbour(of: c, toward: .up) == b)
        #expect(layout.neighbour(of: a, toward: .left) == nil)
        #expect(layout.neighbour(of: b, toward: .right) == nil)
    }
}
