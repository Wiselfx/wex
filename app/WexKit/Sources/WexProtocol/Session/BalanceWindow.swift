/// Gives a window's panes equal shares (`session.balance_window`). With `keepResized`,
/// splits whose divider was dragged keep their ratio.
public struct BalanceWindow: Hashable, Sendable, Encodable {
    public var session: SessionID
    /// Nil: the active window.
    public var window: WindowID?
    public var keepResized: Bool

    public init(session: SessionID, window: WindowID? = nil, keepResized: Bool = false) {
        self.session = session
        self.window = window
        self.keepResized = keepResized
    }

    enum CodingKeys: String, CodingKey {
        case session, window
        case keepResized = "keep_resized"
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(session, forKey: .session)
        try c.encodeIfPresent(window, forKey: .window)
        if keepResized { try c.encode(true, forKey: .keepResized) }
    }
}
