/// Parameters of the next and previous pane and window calls.
public struct FocusStep: Hashable, Sendable, Encodable {
    public var session: SessionID
    public var wrap: Bool

    public init(session: SessionID, wrap: Bool = true) {
        self.session = session
        self.wrap = wrap
    }
}
