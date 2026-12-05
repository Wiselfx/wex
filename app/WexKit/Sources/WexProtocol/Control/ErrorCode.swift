public enum ErrorCode: String, Hashable, Sendable, Codable {
    case badRequest = "bad_request"
    case notFound = "not_found"
    case unsupportedRevision = "unsupported_revision"
    case limitReached = "limit_reached"
    case `internal`
}
