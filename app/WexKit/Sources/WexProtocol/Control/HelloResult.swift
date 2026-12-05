public struct HelloResult: Hashable, Sendable, Codable {
    public var server: Software
    public var apiRevision: UInt32
    public var snapshotFormat: UInt16
    public var hostname: String
    /// Event sequence number at hello time; later events with `seq` at or below it are stale.
    public var seq: UInt64
    public var limits: Limits

    enum CodingKeys: String, CodingKey {
        case server, hostname, seq, limits
        case apiRevision = "api_revision"
        case snapshotFormat = "snapshot_format"
    }
}
