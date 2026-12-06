public struct WindowRef: Hashable, Sendable, Encodable {
    public var session: SessionID
    /// Nil: the active window.
    public var window: WindowID?

    public init(session: SessionID, window: WindowID? = nil) {
        self.session = session
        self.window = window
    }
}
