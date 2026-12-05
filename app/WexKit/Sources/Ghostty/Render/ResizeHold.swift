/// Keeps the last frame on screen after a full-screen program's terminal is resized, until
/// the program has redrawn for the new size.
///
/// A resize clips or blanks the alternate screen at once; the program's redraw arrives a
/// round trip later. Drawing in between flashes a half-empty screen. The hold ends one frame
/// after output follows the resize (the redraw), or at `timeout` when none comes.
public struct ResizeHold: Sendable {
    public var timeout: Duration
    /// After the first output: a frame for the rest of a redraw written in pieces.
    public var settle: Duration
    private var size: (cols: UInt16, rows: UInt16)?
    private var hold: (until: ContinuousClock.Instant, offset: UInt64, output: Bool)?

    public init(timeout: Duration = .milliseconds(150), settle: Duration = .milliseconds(12)) {
        self.timeout = timeout
        self.settle = settle
    }

    /// Whether to capture a new frame now. `offset`: output bytes applied so far.
    public mutating func shouldUpdate(
        cols: UInt16, rows: UInt16, alternateScreen: Bool, offset: UInt64, at now: ContinuousClock.Instant
    ) -> Bool {
        if let size, size != (cols, rows), alternateScreen {
            hold = (now + timeout, offset, false)
        }
        size = (cols, rows)
        guard var current = hold else { return true }
        if !current.output, offset > current.offset {
            current.output = true
            current.until = min(current.until, now + settle)
        }
        if now >= current.until {
            hold = nil
            return true
        }
        hold = current
        return false
    }

    public var isHolding: Bool { hold != nil }

    /// Forgets the size (a new terminal): its first size never holds.
    public mutating func reset() {
        size = nil
        hold = nil
    }
}
