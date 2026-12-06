import Foundation
import Testing
@testable import Ghostty

@Suite("Scroll motion")
struct ScrollMotionTests {
    func history(at row: Int, maxTop: Int = 1000) -> ScrollMotion {
        var motion = ScrollMotion()
        motion.rowHeight = 10
        motion.showHistory(maxTop: maxTop)
        motion.jump(to: row)
        return motion
    }

    /// Steps 120 Hz frames from `start` until nothing moves (at most `limit` seconds).
    func settle(_ motion: inout ScrollMotion, from start: Double = 1, limit: Double = 10) -> Double {
        var time = start
        while motion.isMoving, time < start + limit {
            time += 1.0 / 120
            motion.step(to: time)
        }
        return time
    }

    @Test func dragFollowsTheFinger() {
        var motion = history(at: 500)
        motion.beginDrag()
        motion.drag(points: 25)
        #expect(motion.position == 497.5)
        motion.drag(points: -50)
        #expect(motion.position == 502.5)
    }

    @Test func slowReleaseSettlesOnTheNearestRow() {
        var motion = history(at: 500)
        motion.beginDrag()
        motion.drag(points: 4)
        motion.endDrag(velocity: 5, at: 1)
        _ = settle(&motion)
        #expect(motion.position == 500)
        #expect(!motion.isMoving)
    }

    @Test func flingTravelsAsUIKitDecelerationAndRestsOnARow() {
        var motion = history(at: 500)
        motion.beginDrag()
        motion.endDrag(velocity: -1000, at: 1)
        _ = settle(&motion)
        // Total distance of a 0.998/ms decay from 1000 pt/s: v / (1000 · -ln 0.998) ≈ 499.5 pt.
        let expected = 1000 / (1000 * -log(0.998)) / 10
        #expect(abs(motion.position - (500 + expected)) < 1)
        #expect(motion.position == motion.position.rounded())
    }

    @Test func flingStopsDeadAtTheEnds() {
        var motion = history(at: 5, maxTop: 100)
        motion.beginDrag()
        motion.endDrag(velocity: 5000, at: 1)
        motion.step(to: 1.2)
        #expect(motion.position == 0)
        #expect(!motion.isFlinging(at: 1.3))
        motion.beginDrag()
        motion.drag(points: 100)
        #expect(motion.position == 0)
    }

    @Test func touchStopsAFlingWhereItIs() {
        var motion = history(at: 500)
        motion.beginDrag()
        motion.endDrag(velocity: -2000, at: 1)
        motion.step(to: 1.05)
        #expect(motion.isFlinging(at: 1.05))
        motion.touchDown()
        let stopped = motion.position
        #expect(motion.isFlinging(at: 1.06))
        motion.step(to: 1.06)
        #expect(abs(motion.position - stopped) < 0.5)
        #expect(!motion.isFlinging(at: 1.2))
    }

    @Test func animatedMoveArrivesExactly() {
        var motion = history(at: 0)
        motion.animate(to: 400)
        motion.step(to: 1)
        #expect(motion.position > 0 && motion.position < 400)
        _ = settle(&motion, from: 1)
        #expect(motion.position == 400)
    }

    @Test func historyShrinkingClampsThePosition() {
        var motion = history(at: 900)
        motion.showHistory(maxTop: 300)
        #expect(motion.position == 300)
    }

    @Test func renumberingMovesWithTheText() {
        var motion = history(at: 500)
        motion.beginDrag()
        motion.drag(points: 5)
        motion.shift(rows: -20)
        #expect(motion.position == 479.5)
        #expect(motion.isTracking)
    }

    @Test func wheelGivesWholeLinesAndKeepsTheRest() {
        var motion = ScrollMotion()
        motion.rowHeight = 10
        motion.showWheel()
        motion.beginDrag()
        motion.drag(points: -35)
        #expect(motion.takeLines() == 3)
        motion.drag(points: -5)
        #expect(motion.takeLines() == 1)
        motion.drag(points: 12)
        #expect(motion.takeLines() == -1)
    }

    @Test func wheelFlingKeepsSendingLines() {
        var motion = ScrollMotion()
        motion.rowHeight = 10
        motion.showWheel()
        motion.beginDrag()
        motion.endDrag(velocity: -1000, at: 1)
        var lines = 0
        var time = 1.0
        while motion.isMoving, time < 5 {
            time += 1.0 / 120
            motion.step(to: time)
            lines += motion.takeLines()
        }
        #expect(lines >= 48 && lines <= 50)
    }
}
