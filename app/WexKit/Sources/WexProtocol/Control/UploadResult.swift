public struct UploadResult: Hashable, Sendable, Codable {
    /// One-time ticket for `PUT url?ticket=…` with exactly the reserved size; valid 120 s.
    public var ticket: String
    public var url: String
    /// Absolute path of the file on the server once the PUT succeeds.
    public var path: String
}
