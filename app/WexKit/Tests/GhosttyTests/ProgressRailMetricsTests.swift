import Testing
@testable import Ghostty

@Suite("Progress rail")
struct ProgressRailMetricsTests {
    @Test func emptyFillIsAsWideAsTheTrackIsThick() {
        #expect(ProgressRailMetrics.fillWidth(fraction: 0, track: 200) == 4)
        #expect(ProgressRailMetrics.fillWidth(fraction: 0.01, track: 200) == 4)
    }

    @Test func fillIsTheFractionOfTheTrack() {
        #expect(ProgressRailMetrics.fillWidth(fraction: 0.5, track: 200) == 100)
        #expect(ProgressRailMetrics.fillWidth(fraction: 1, track: 200) == 200)
    }

    @Test func fractionsAreClampedAndTrackBoundsTheFill() {
        #expect(ProgressRailMetrics.fillWidth(fraction: 2, track: 200) == 200)
        #expect(ProgressRailMetrics.fillWidth(fraction: -1, track: 200) == 4)
        #expect(ProgressRailMetrics.fillWidth(fraction: .nan, track: 200) == 4)
        #expect(ProgressRailMetrics.fillWidth(fraction: 0, track: 3) == 3)
        #expect(ProgressRailMetrics.fillWidth(fraction: 0.5, track: 0) == 0)
    }

    @Test func sheenSweepsOncePerPeriod() {
        #expect(ProgressRailMetrics.sheenPhase(at: 0) == 0)
        #expect(abs(ProgressRailMetrics.sheenPhase(at: 0.8) - 0.5) < 1e-9)
        #expect(abs(ProgressRailMetrics.sheenPhase(at: 1.6 + 0.4) - 0.25) < 1e-9)
    }

    @Test func sheenStartsOutsideAndEndsAtTheFarEnd() {
        #expect(ProgressRailMetrics.sheenOffset(phase: 0, fill: 100) == -40)
        #expect(abs(ProgressRailMetrics.sheenOffset(phase: 1, fill: 100) - 100) < 1e-9)
    }
}
