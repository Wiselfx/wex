import Testing
@testable import Ghostty

@Suite("Marquee metrics")
struct MarqueeMetricsTests {
    func metrics(content: Double, container: Double) -> MarqueeMetrics {
        MarqueeMetrics(content: content, container: container, speed: 22, gap: 14, fade: 5)
    }

    @Test func equalWidthsDoNotScroll() {
        #expect(!metrics(content: 200, container: 200).overflows)
        #expect(!metrics(content: 199, container: 200).overflows)
    }

    @Test func toleranceBoundary() {
        #expect(!metrics(content: 200.5, container: 200).overflows)
        #expect(metrics(content: 200.51, container: 200).overflows)
        #expect(metrics(content: 300, container: 200).overflows)
    }

    @Test func emptyContentNeverScrolls() {
        #expect(!metrics(content: 0, container: 0).overflows)
        #expect(!metrics(content: 0, container: 200).overflows)
    }

    @Test func passTravelsContentPlusGap() {
        let m = metrics(content: 300, container: 200)
        #expect(m.travel == 314)
        #expect(abs(m.duration - 314.0 / 22.0) < 1e-9)
        #expect(abs(m.duration - 14.27) < 0.005)
    }

    @Test func durationNeedsPositiveSpeed() {
        let still = MarqueeMetrics(content: 300, container: 200, speed: 0, gap: 14, fade: 5)
        #expect(still.duration == 0)
    }

    @Test func fadeFractionIsFadeOverContainer() {
        #expect(metrics(content: 300, container: 200).fadeFraction == 0.025)
        #expect(metrics(content: 300, container: 10).fadeFraction == 0.5)
    }

    @Test func fadeFractionCapsOnTinyContainers() {
        #expect(metrics(content: 300, container: 1).fadeFraction == 0.5)
        #expect(metrics(content: 300, container: 0).fadeFraction == 0.5)
    }
}
