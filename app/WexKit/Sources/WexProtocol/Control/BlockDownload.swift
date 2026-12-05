public struct BlockDownload: Hashable, Sendable, Codable {
    public var block: BlockID
    /// Absolute, `~/…`, `file://HOST/…`, or relative to the block's working directory.
    public var path: String
    /// The `version` of a held copy; when current, the server issues no ticket.
    public var ifNoneMatch: String?

    public init(block: BlockID, path: String, ifNoneMatch: String? = nil) {
        self.block = block
        self.path = path
        self.ifNoneMatch = ifNoneMatch
    }

    enum CodingKeys: String, CodingKey {
        case block, path
        case ifNoneMatch = "if_none_match"
    }
}
