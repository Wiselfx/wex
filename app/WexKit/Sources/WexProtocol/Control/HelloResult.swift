public struct HelloResult: Hashable, Sendable, Codable {
    public var server: Software
    public var apiRevision: UInt32
    public var snapshotFormat: UInt16
    public var hostname: String
    /// Picked when the server starts; a change means it restarted. Empty from servers that
    /// predate it.
    public var instance: String
    /// Event sequence number at hello time; later events with `seq` at or below it are stale.
    public var seq: UInt64
    public var limits: Limits

    enum CodingKeys: String, CodingKey {
        case server, hostname, instance, seq, limits
        case apiRevision = "api_revision"
        case snapshotFormat = "snapshot_format"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        server = try c.decode(Software.self, forKey: .server)
        apiRevision = try c.decode(UInt32.self, forKey: .apiRevision)
        snapshotFormat = try c.decode(UInt16.self, forKey: .snapshotFormat)
        hostname = try c.decode(String.self, forKey: .hostname)
        instance = try c.decodeIfPresent(String.self, forKey: .instance) ?? ""
        seq = try c.decode(UInt64.self, forKey: .seq)
        limits = try c.decode(Limits.self, forKey: .limits)
    }
}
