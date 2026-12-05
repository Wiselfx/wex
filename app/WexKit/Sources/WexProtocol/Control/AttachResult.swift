public struct AttachResult: Hashable, Sendable, Codable {
    /// One-time ticket for `path?ticket=…`, valid for 30 seconds.
    public var ticket: String
    public var path: String
}
