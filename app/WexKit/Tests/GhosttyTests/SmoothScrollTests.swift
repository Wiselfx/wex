import Testing
@testable import Ghostty

@Suite("Smooth scroll")
struct SmoothScrollTests {
    func rows(_ count: Int, tag: String) -> [RenderRow] {
        (0 ..< count).map { y in
            RenderRow(y: y, id: RenderRowID(high: 0, low: UInt64(y)), cells: [.blank])
        }
    }

    @Test func outputKeepsHistoryRows() {
        var scroll = SmoothScroll()
        scroll.store(rows(4, tag: "history"), top: 3)
        scroll.store(rows(4, tag: "live"), top: 10)
        scroll.forget(from: 10)
        // History row 6 still fills the strip below viewport 2..5; live rows are gone.
        #expect(scroll.place(position: 2.5, count: 4, maxTop: 10) == .init(top: 2, shift: 0.5, edge: 6))
        #expect(scroll.place(position: 9.5, count: 4, maxTop: 10).edge == nil)
    }

    @Test func wholeRowsNeedNoEdge() {
        let scroll = SmoothScroll()
        #expect(scroll.place(position: 7, count: 4, maxTop: 10) == .init(top: 7, shift: 0, edge: nil))
    }

    @Test func usesTheRowBelowWhenItWasSeen() {
        var scroll = SmoothScroll()
        scroll.store(rows(4, tag: "live"), top: 10)
        // Leaving the bottom: viewport 9..12 shifted up by 0.75; row 13 was in view.
        let placement = scroll.place(position: 9.75, count: 4, maxTop: 10)
        #expect(placement == .init(top: 9, shift: 0.75, edge: 13))
        let drawn = scroll.rows(rows(4, tag: "view"), placement: placement)
        #expect(drawn.map(\.y) == [0, 1, 2, 3, 4])
    }

    @Test func usesTheRowAboveWhenMovingTowardLiveOutput() {
        var scroll = SmoothScroll()
        scroll.store(rows(4, tag: "old"), top: 2)
        // Rows 2..5 seen; position 2.25: the row below (6) is unknown, the row above (2) known.
        let placement = scroll.place(position: 2.25, count: 4, maxTop: 10)
        #expect(placement == .init(top: 3, shift: -0.75, edge: 2))
        #expect(scroll.rows(rows(4, tag: "view"), placement: placement).map(\.y) == [-1, 0, 1, 2, 3])
    }

    @Test func unseenEdgesFallBackToTheBackground() {
        let scroll = SmoothScroll()
        #expect(scroll.place(position: 5.5, count: 4, maxTop: 10) == .init(top: 5, shift: 0.5, edge: nil))
    }

    @Test func overscrollShiftsPastTheEnds() {
        var scroll = SmoothScroll()
        scroll.store(rows(4, tag: "x"), top: 0)
        #expect(scroll.place(position: -0.375, count: 4, maxTop: 10) == .init(top: 0, shift: -0.375, edge: nil))
        scroll.store(rows(4, tag: "x"), top: 10)
        #expect(scroll.place(position: 10.625, count: 4, maxTop: 10) == .init(top: 10, shift: 0.625, edge: nil))
        #expect(scroll.place(position: 3, count: 4, maxTop: 0).top == 0)
    }

    @Test func forgetsRowsFarAway() {
        var scroll = SmoothScroll()
        scroll.store(rows(4, tag: "a"), top: 0)
        for top in stride(from: 4, through: 200, by: 4) {
            scroll.store(rows(4, tag: "b"), top: top)
        }
        #expect(scroll.place(position: 0.5, count: 4, maxTop: 300).edge == nil)
        scroll.forget()
        #expect(scroll.place(position: 199.5, count: 4, maxTop: 300).edge == nil)
    }
}
