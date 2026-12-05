/// On-screen modifier keys: a tap applies the modifier to the next key, a second tap
/// within ``lockInterval`` locks it until tapped again, a later second tap cancels it.
public struct StickyModifiers: Hashable, Sendable {
    public enum State: Sendable {
        case off
        /// Applies to the next key only.
        case once
        case locked
    }

    public private(set) var pending: KeyModifiers = []
    public private(set) var locked: KeyModifiers = []
    private var lastTap: KeyModifiers = []
    private var lastTapTime: Double = -.infinity

    /// Seconds between two taps that lock a modifier.
    public static let lockInterval = 0.35

    public init() {}

    /// Everything that applies to the next key.
    public var active: KeyModifiers { pending.union(locked) }

    public func state(of modifier: KeyModifiers) -> State {
        if locked.isSuperset(of: modifier) { return .locked }
        if pending.isSuperset(of: modifier) { return .once }
        return .off
    }

    /// A tap on `modifier`'s key at `time` (seconds, any monotonic clock).
    public mutating func tap(_ modifier: KeyModifiers, at time: Double) {
        defer {
            lastTap = modifier
            lastTapTime = time
        }
        switch state(of: modifier) {
        case .off:
            pending.formUnion(modifier)
        case .once:
            pending.subtract(modifier)
            if lastTap == modifier, time - lastTapTime <= Self.lockInterval {
                locked.formUnion(modifier)
            }
        case .locked:
            locked.subtract(modifier)
            lastTapTime = -.infinity
        }
    }

    /// Returns the modifiers for a key press and releases the one-shot ones.
    public mutating func consume() -> KeyModifiers {
        let modifiers = active
        pending = []
        return modifiers
    }
}
