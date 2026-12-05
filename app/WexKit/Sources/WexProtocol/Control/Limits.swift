public struct Limits: Hashable, Sendable, Codable {
    public var maxBlocks: UInt32
    /// Scrollback budget per block, at uncompressed page size.
    public var scrollbackBytes: UInt64

    enum CodingKeys: String, CodingKey {
        case maxBlocks = "max_blocks"
        case scrollbackBytes = "scrollback_bytes"
    }
}
