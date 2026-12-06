public struct SwapBlocks: Hashable, Sendable, Encodable {
    public var session: SessionID
    public var block: BlockID
    public var otherBlock: BlockID

    public init(session: SessionID, block: BlockID, otherBlock: BlockID) {
        self.session = session
        self.block = block
        self.otherBlock = otherBlock
    }

    enum CodingKeys: String, CodingKey {
        case session, block
        case otherBlock = "other_block"
    }
}
