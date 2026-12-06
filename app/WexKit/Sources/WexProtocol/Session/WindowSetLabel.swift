public struct WindowSetLabel: Hashable, Sendable, Encodable {
    public var session: SessionID
    public var window: WindowID
    /// Empty: the label the server picked.
    public var label: String

    public init(session: SessionID, window: WindowID, label: String) {
        self.session = session
        self.window = window
        self.label = label
    }
}
