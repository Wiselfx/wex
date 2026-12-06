import Testing
@testable import Ghostty

@Suite("Row stagger")
struct RowStaggerTests {
    @Test func aLoneRowStartsAtOnce() {
        #expect(RowStagger.delay(index: 0, count: 1) == 0)
        #expect(RowStagger.delay(index: 0, count: 0) == 0)
    }

    @Test func twoRowsAreOneStepApart() {
        #expect(RowStagger.delay(index: 0, count: 2) == 0)
        #expect(RowStagger.delay(index: 1, count: 2) == 0.045)
    }

    @Test func fiveRowsKeepTheStep() {
        // 0.35 / 4 is above the step, so the step rules.
        #expect(abs(RowStagger.delay(index: 4, count: 5) - 0.18) < 1e-9)
    }

    @Test func thirtyRowsEndAtTheSpan() {
        #expect(abs(RowStagger.delay(index: 29, count: 30) - 0.35) < 1e-9)
        #expect(RowStagger.delay(index: 10, count: 30) < RowStagger.delay(index: 11, count: 30))
    }

    @Test func noRowWaitsLongerThanTheSpan() {
        for count in [2, 5, 8, 9, 30, 200] {
            #expect(RowStagger.delay(index: count - 1, count: count) <= RowStagger.span + 1e-9)
        }
    }
}
