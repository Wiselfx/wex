public struct Hello: Hashable, Sendable, Codable {
    public var client: Software
    public var apiRevision: UInt32
    /// Snapshot formats the client decodes, newest first.
    public var snapshotFormats: [UInt16]

    public init(client: Software, apiRevision: UInt32 = Wire.apiRevision, snapshotFormats: [UInt16] = [Wire.snapshotFormat]) {
        self.client = client
        self.apiRevision = apiRevision
        self.snapshotFormats = snapshotFormats
    }

    enum CodingKeys: String, CodingKey {
        case client
        case apiRevision = "api_revision"
        case snapshotFormats = "snapshot_formats"
    }
}
