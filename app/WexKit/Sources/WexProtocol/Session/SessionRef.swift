public struct SessionRef: Hashable, Sendable, Codable {
    public var session: SessionID

    public init(session: SessionID) {
        self.session = session
    }
}
