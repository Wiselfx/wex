public struct BlockUpload: Hashable, Sendable, Codable {
    public var block: BlockID
    /// File name; the server keeps only its last path component.
    public var name: String
    /// Exact size in bytes.
    public var size: UInt64

    public init(block: BlockID, name: String, size: UInt64) {
        self.block = block
        self.name = name
        self.size = size
    }
}
