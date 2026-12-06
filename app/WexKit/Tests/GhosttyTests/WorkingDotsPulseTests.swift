import Testing
@testable import Ghostty

@Suite("Working dots pulse")
struct WorkingDotsPulseTests {
    @Test func restsAtStartAndForTheSecondHalf() {
        #expect(WorkingDotsPulse.dotLevel(phase: 0) == 0)
        #expect(WorkingDotsPulse.dotLevel(phase: 0.5) == 0)
        #expect(WorkingDotsPulse.dotLevel(phase: 0.75) == 0)
        #expect(WorkingDotsPulse.dotLevel(phase: 0.999) == 0)
    }

    @Test func peaksAtAQuarter() {
        #expect(WorkingDotsPulse.dotLevel(phase: 0.25) == 1)
    }

    @Test func riseAndFallAreSymmetricSmoothsteps() {
        #expect(abs(WorkingDotsPulse.dotLevel(phase: 0.125) - 0.5) < 1e-9)
        #expect(abs(WorkingDotsPulse.dotLevel(phase: 0.375) - 0.5) < 1e-9)
        #expect(WorkingDotsPulse.dotLevel(phase: 0.0625) < 0.5)
    }

    @Test func wholeCyclesAreIgnored() {
        #expect(WorkingDotsPulse.dotLevel(phase: 1.25) == 1)
        #expect(WorkingDotsPulse.dotLevel(phase: -0.75) == 1)
        #expect(WorkingDotsPulse.dotLevel(phase: .nan) == 0)
    }

    @Test func dotsTrailByAThirdOfACycle() {
        // At 0.3 s the first dot is at its peak; the second has not started to rise.
        #expect(WorkingDotsPulse.level(of: 0, at: 0.3) == 1)
        #expect(WorkingDotsPulse.level(of: 1, at: 0.3) < 0.1)
        #expect(abs(WorkingDotsPulse.level(of: 1, at: 0.3 + WorkingDotsPulse.period / 3) - 1) < 1e-9)
    }
}
