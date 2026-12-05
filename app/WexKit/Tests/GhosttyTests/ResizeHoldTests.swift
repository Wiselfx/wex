import Testing
@testable import Ghostty

@Suite("Resize hold")
struct ResizeHoldTests {
    let start = ContinuousClock.now

    func update(
        _ hold: inout ResizeHold, cols: UInt16, rows: UInt16, alternateScreen: Bool, offset: UInt64, at now: ContinuousClock.Instant
    ) -> Bool {
        hold.shouldUpdate(cols: cols, rows: rows, alternateScreen: alternateScreen, offset: offset, at: now)
    }

    @Test func primaryScreenResizesDrawAtOnce() {
        var hold = ResizeHold()
        #expect(update(&hold, cols: 80, rows: 24, alternateScreen: false, offset: 0, at: start))
        #expect(update(&hold, cols: 80, rows: 12, alternateScreen: false, offset: 0, at: start))
        #expect(!hold.isHolding)
    }

    @Test func alternateScreenHoldsUntilTheRedraw() {
        var hold = ResizeHold(timeout: .milliseconds(150), settle: .milliseconds(12))
        #expect(update(&hold, cols: 80, rows: 24, alternateScreen: true, offset: 100, at: start))
        #expect(!update(&hold, cols: 80, rows: 12, alternateScreen: true, offset: 100, at: start))
        #expect(!update(&hold, cols: 80, rows: 12, alternateScreen: true, offset: 100, at: start + .milliseconds(40)))
        // The redraw starts: one more short wait for the rest of it.
        #expect(!update(&hold, cols: 80, rows: 12, alternateScreen: true, offset: 900, at: start + .milliseconds(50)))
        #expect(update(&hold, cols: 80, rows: 12, alternateScreen: true, offset: 1200, at: start + .milliseconds(63)))
        #expect(!hold.isHolding)
    }

    @Test func holdsEndAtTheTimeout() {
        var hold = ResizeHold(timeout: .milliseconds(150))
        _ = update(&hold, cols: 80, rows: 24, alternateScreen: true, offset: 0, at: start)
        #expect(!update(&hold, cols: 100, rows: 24, alternateScreen: true, offset: 0, at: start))
        #expect(!update(&hold, cols: 100, rows: 24, alternateScreen: true, offset: 0, at: start + .milliseconds(149)))
        #expect(update(&hold, cols: 100, rows: 24, alternateScreen: true, offset: 0, at: start + .milliseconds(150)))
    }

    @Test func aFirstSizeNeverHolds() {
        var hold = ResizeHold()
        #expect(update(&hold, cols: 80, rows: 24, alternateScreen: true, offset: 0, at: start))
        hold.reset()
        #expect(update(&hold, cols: 40, rows: 10, alternateScreen: true, offset: 0, at: start))
    }
}
