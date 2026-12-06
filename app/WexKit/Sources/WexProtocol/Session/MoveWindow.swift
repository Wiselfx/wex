public struct MoveWindow: Hashable, Sendable, Encodable {
    public var session: SessionID
    public var window: WindowID
    /// Nil: to the end.
    public var beforeWindow: WindowID?

    public init(session: SessionID, window: WindowID, beforeWindow: WindowID?) {
        self.session = session
        self.window = window
        self.beforeWindow = beforeWindow
    }

    enum CodingKeys: String, CodingKey {
        case session, window
        case beforeWindow = "before_window"
    }
}
