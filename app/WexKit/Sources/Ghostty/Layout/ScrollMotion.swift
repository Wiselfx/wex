import Foundation

/// Scroll physics for the terminal, in rows: a finger drags the position, a fling carries
/// it on with momentum, and at rest it settles on a whole row. Stepped once per display
/// frame with the frame's target time, so every frame shows where the motion is at the
/// moment the frame appears.
///
/// - History: the position is the fractional viewport top row, held in `0 ... maxTop`
///   (top of history to live output). It never goes past either end: a fling that reaches
///   one stops there.
/// - Wheel (full-screen programs, mouse tracking): motion has no ends; whole rows moved
///   are taken as wheel lines (``takeLines()``), the remainder kept.
///
/// Momentum decays as UIKit's normal deceleration (0.998 per millisecond), integrated
/// exactly per frame; it ends below 10 points per second. The settle eases toward the
/// nearest row with a 50 ms time constant.
public struct ScrollMotion: Sendable {
    public enum Mode: Sendable {
        case history
        case wheel
    }

    public private(set) var mode: Mode = .history
    /// History: fractional viewport top row.
    public private(set) var position: Double = 0
    public private(set) var maxTop: Double = 0
    /// A finger is dragging.
    public private(set) var isTracking = false
    /// Row height in points: converts finger travel to rows.
    public var rowHeight: Double = 16

    /// Fling velocity, rows per second (positive: toward live output).
    private var velocity: Double = 0
    private var isFlingActive = false
    /// Target time of the last frame stepped.
    private var lastTime: Double?
    /// When a fling last moved the position.
    private var lastFlingTime: Double = -.infinity
    /// An animated move's destination row.
    private var target: Double?
    /// Wheel: rows moved and not yet taken as lines.
    private var wheelRows: Double = 0

    public static let decelerationPerMillisecond = 0.998
    /// Slowest fling, points per second.
    public static let minimumFlingSpeed = 10.0
    /// Time constant of the settle onto a whole row, and of animated moves.
    public static let settleTime = 0.05
    /// Rows from a whole row within which the position counts as resting on it.
    public static let restTolerance = 0.01

    public init() {}

    /// Something moves: a finger, a fling, the settle or an animated move.
    public var isMoving: Bool {
        isTracking || isFlingActive || target != nil || (mode == .history && !isOnRow)
    }

    /// A fling is moving the position, or was a moment before `now`: a touch now stops it,
    /// and should do nothing else.
    public func isFlinging(at now: Double) -> Bool {
        isFlingActive || now - lastFlingTime < 0.05
    }

    /// At rest, the position is exactly on a row (the settle's last step puts it there).
    private var isOnRow: Bool {
        position == position.rounded()
    }

    // MARK: Mode

    /// History with viewport tops `0 ... maxTop`. Keeps the position inside them.
    public mutating func showHistory(maxTop: Int) {
        if mode != .history {
            mode = .history
            stop()
            wheelRows = 0
        }
        self.maxTop = Double(max(maxTop, 0))
        let clamped = clamp(position)
        if clamped != position {
            position = clamped
            if isFlingActive { endFling() }
        }
        if let target { self.target = clamp(target) }
    }

    public mutating func showWheel() {
        guard mode != .wheel else { return }
        mode = .wheel
        stop()
        wheelRows = 0
    }

    // MARK: Finger

    /// A finger came down: whatever moved stops where it is.
    public mutating func touchDown() {
        stop()
    }

    public mutating func beginDrag() {
        stop()
        isTracking = true
    }

    /// The finger moved `points` (positive: down, which shows earlier rows).
    public mutating func drag(points: Double) {
        move(rows: -points / rowHeight)
    }

    /// The finger lifted moving at `points` per second (positive: down).
    public mutating func endDrag(velocity points: Double, at now: Double) {
        isTracking = false
        guard abs(points) >= Self.minimumFlingSpeed else { return }
        velocity = -points / rowHeight
        isFlingActive = true
        lastTime = now
        lastFlingTime = now
    }

    /// Ends any fling, settle or animated move where it is; a drag continues.
    public mutating func stop() {
        endFling()
        target = nil
        lastTime = nil
    }

    // MARK: Programmatic

    /// Jumps to `row` at once (history).
    public mutating func jump(to row: Int) {
        stop()
        position = clamp(Double(row))
    }

    /// Moves to `row` over a short ease (history).
    public mutating func animate(to row: Int) {
        endFling()
        target = clamp(Double(row))
    }

    /// The terminal renumbered its rows by `rows` (history trimmed, text reflowed): moves
    /// with them, so the same text stays in view, without ending a drag or fling.
    public mutating func shift(rows: Int) {
        position = clamp(position + Double(rows))
        if let target { self.target = clamp(target + Double(rows)) }
    }

    // MARK: Frames

    /// Advances to the frame shown at `time` (seconds). Returns whether the position or
    /// wheel rows changed.
    @discardableResult
    public mutating func step(to time: Double) -> Bool {
        let dt = lastTime.map { min(max(time - $0, 0), 0.1) } ?? (1.0 / 120)
        lastTime = time
        let before = (position, wheelRows)
        if isFlingActive {
            let decay = pow(Self.decelerationPerMillisecond, dt * 1000)
            // Exact distance under exponential decay over dt.
            let distance = velocity * (decay - 1) / (1000 * log(Self.decelerationPerMillisecond))
            velocity *= decay
            if !move(rows: distance) || abs(velocity * rowHeight) < Self.minimumFlingSpeed {
                endFling()
            } else {
                lastFlingTime = time
            }
        } else if !isTracking, mode == .history {
            let goal = target ?? position.rounded()
            let gap = goal - position
            if abs(gap) < Self.restTolerance {
                position = goal
                target = nil
            } else {
                position += gap * (1 - exp(-dt / Self.settleTime))
            }
        }
        if !isMoving { lastTime = nil }
        return before != (position, wheelRows)
    }

    // MARK: Wheel

    /// Whole rows moved since the last call (negative: up, toward earlier rows); the
    /// remainder stays for the next.
    public mutating func takeLines() -> Int {
        let lines = Int(wheelRows)
        wheelRows -= Double(lines)
        return lines
    }

    // MARK: Private

    /// Moves by `rows`; false when an end of history stopped the move short.
    @discardableResult
    private mutating func move(rows: Double) -> Bool {
        switch mode {
        case .wheel:
            wheelRows += rows
            return true
        case .history:
            let next = position + rows
            position = clamp(next)
            return position == next
        }
    }

    private func clamp(_ row: Double) -> Double {
        min(max(row, 0), maxTop)
    }

    private mutating func endFling() {
        isFlingActive = false
        velocity = 0
    }
}
