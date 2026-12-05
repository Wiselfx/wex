/// An error response from the server.
public struct ServerError: Error, Hashable, Sendable, Codable {
    public var code: ErrorCode
    public var message: String
}
