public struct SessionSummary: Hashable, Sendable, Decodable, Identifiable {
    public var id: SessionID
    public var label: String
    public var revision: UInt64
    public var windows: UInt32
    public var blocks: UInt32
}
