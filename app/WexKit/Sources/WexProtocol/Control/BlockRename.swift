public struct BlockRename: Hashable, Sendable, Codable {
    public var block: BlockID
    public var name: String

    public init(block: BlockID, name: String) {
        self.block = block
        self.name = name
    }
}
