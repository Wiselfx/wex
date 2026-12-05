/// When to capture frames while a program holds rendering (synchronized output).
///
/// Programs that redraw a full screen wrap each redraw in a hold, so the screen should keep
/// showing the last complete frame until the hold ends. Capture a frame when the hold
/// starts (the terminal then holds exactly the frame to keep showing), skip updates while
/// it lasts, and give up after `timeout` because a crashed program never releases it.
public struct RenderHoldPolicy: Sendable {
    public var timeout: Duration
    private var heldSince: ContinuousClock.Instant?

    public init(timeout: Duration = .seconds(1)) {
        self.timeout = timeout
    }

    /// Reports a hold change. Returns true when the caller should capture a frame now:
    /// at the start of a hold, before any of the held output is applied.
    public mutating func holdChanged(_ held: Bool, at now: ContinuousClock.Instant) -> Bool {
        if held {
            let starting = heldSince == nil
            heldSince = now
            return starting
        }
        heldSince = nil
        return false
    }

    /// Whether the render state should be updated from the terminal for this frame.
    public mutating func shouldUpdate(at now: ContinuousClock.Instant) -> Bool {
        guard let since = heldSince else { return true }
        if since.duration(to: now) >= timeout {
            heldSince = nil
            return true
        }
        return false
    }

    public var isHolding: Bool { heldSince != nil }
}
