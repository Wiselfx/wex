public struct BlockInfo: Hashable, Sendable, Codable, Identifiable {
    public var id: BlockID
    public var command: [String]
    public var title: String
    public var pwd: String
    public var cols: UInt16
    public var rows: UInt16
    public var state: BlockState
    public var exitCode: Int32?
    /// Unix time in milliseconds.
    public var createdAt: UInt64

    enum CodingKeys: String, CodingKey {
        case id, command, title, pwd, cols, rows, state
        case exitCode = "exit_code"
        case createdAt = "created_at"
    }
}
