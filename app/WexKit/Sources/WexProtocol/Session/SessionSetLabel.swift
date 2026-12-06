public struct SessionSetLabel: Hashable, Sendable, Encodable {
    public var session: SessionID
    /// Empty: the label the server picked.
    public var label: String

    public init(session: SessionID, label: String) {
        self.session = session
        self.label = label
    }
}
