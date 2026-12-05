/// Text typed into a block, as a keyboard would (64 KiB of UTF-8 at most).
public struct BlockWrite: Hashable, Sendable, Codable {
    public var block: BlockID
    public var data: String

    public init(block: BlockID, data: String) {
        self.block = block
        self.data = data
    }
}
