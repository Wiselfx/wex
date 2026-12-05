public struct BlockRef: Hashable, Sendable, Codable {
    public var block: BlockID

    public init(block: BlockID) {
        self.block = block
    }
}
