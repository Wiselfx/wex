public struct DownloadResult: Hashable, Sendable, Codable {
    /// Absolute path of the file on the server.
    public var path: String
    public var name: String
    public var size: UInt64
    /// Modification time, Unix milliseconds.
    public var modifiedMS: UInt64
    /// Opaque; changes when the file does.
    public var version: String
    /// The held copy is current; no ticket.
    public var notModified: Bool
    /// One-time ticket for `GET url?ticket=…`; valid 120 s.
    public var ticket: String?
    public var url: String?

    enum CodingKeys: String, CodingKey {
        case path, name, size, version, ticket, url
        case modifiedMS = "modified_ms"
        case notModified = "not_modified"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = try c.decode(String.self, forKey: .path)
        name = try c.decode(String.self, forKey: .name)
        size = try c.decode(UInt64.self, forKey: .size)
        modifiedMS = try c.decodeIfPresent(UInt64.self, forKey: .modifiedMS) ?? 0
        version = try c.decode(String.self, forKey: .version)
        notModified = try c.decodeIfPresent(Bool.self, forKey: .notModified) ?? false
        ticket = try c.decodeIfPresent(String.self, forKey: .ticket)
        url = try c.decodeIfPresent(String.self, forKey: .url)
    }
}
