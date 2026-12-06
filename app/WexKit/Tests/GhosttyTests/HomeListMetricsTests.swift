import Testing
@testable import Ghostty

@Suite("Home list metrics")
struct HomeListMetricsTests {
    private func radii(_ top: Double, _ bottom: Double) -> HomeListMetrics.CornerRadii {
        .init(topLeading: top, topTrailing: top, bottomLeading: bottom, bottomTrailing: bottom)
    }

    @Test func firstRowOfManyRoundsTheTop() {
        #expect(HomeListMetrics.cornerRadii(position: 0, count: 3) == radii(25, 0))
    }

    @Test func lastRowOfManyRoundsTheBottom() {
        #expect(HomeListMetrics.cornerRadii(position: 2, count: 3) == radii(0, 25))
    }

    @Test func aLoneRowRoundsAllFour() {
        #expect(HomeListMetrics.cornerRadii(position: 0, count: 1) == radii(25, 25))
    }

    @Test func middleRowsAreSquare() {
        #expect(HomeListMetrics.cornerRadii(position: 1, count: 3) == radii(0, 0))
        #expect(HomeListMetrics.cornerRadii(position: 3, count: 5) == radii(0, 0))
    }

    @Test func twoRowsSplitTheCorners() {
        #expect(HomeListMetrics.cornerRadii(position: 0, count: 2) == radii(25, 0))
        #expect(HomeListMetrics.cornerRadii(position: 1, count: 2) == radii(0, 25))
    }

    @Test func separatorsStartUnderTheTitleAndEndEarly() {
        #expect(HomeListMetrics.separatorLeadingInset == 61)
        #expect(HomeListMetrics.separatorTrailingInset == 20)
    }

    @Test func everyRowButTheLastHasASeparator() {
        #expect(HomeListMetrics.showsSeparator(position: 0, count: 3))
        #expect(HomeListMetrics.showsSeparator(position: 1, count: 3))
        #expect(!HomeListMetrics.showsSeparator(position: 2, count: 3))
        #expect(!HomeListMetrics.showsSeparator(position: 0, count: 1))
    }

    @Test func headingTopIsLessForTheFirstSession() {
        #expect(HomeListMetrics.headingTop(isFirst: true) == 6)
        #expect(HomeListMetrics.headingTop(isFirst: false) == 30)
    }

    @Test func theChevronPointsRightWhenFoldedAndDownWhenOpen() {
        #expect(HomeListMetrics.chevronAngle(isFolded: true) == 0)
        #expect(HomeListMetrics.chevronAngle(isFolded: false) == 90)
    }

    @Test func rowsAndTilesHaveTheirSizes() {
        #expect(HomeListMetrics.rowMinHeight == 52)
        #expect(HomeListMetrics.tileSize == 32)
        #expect(HomeListMetrics.hitSize == 44)
        #expect(HomeListMetrics.pressedOpacity == 0.1)
    }
}
