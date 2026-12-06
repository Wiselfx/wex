public struct SessionBlockRef: Hashable, Sendable, Encodable {
    public var session: SessionID
    public var block: BlockID

    public init(session: SessionID, block: BlockID) {
        self.session = session
        self.block = block
    }
}
