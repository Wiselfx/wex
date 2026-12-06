public struct FocusDirectionParams: Hashable, Sendable, Encodable {
    public var session: SessionID
    public var direction: FocusDirection
    public var wrap: Bool

    public init(session: SessionID, direction: FocusDirection, wrap: Bool = false) {
        self.session = session
        self.direction = direction
        self.wrap = wrap
    }
}
