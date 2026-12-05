import Foundation
import WexProtocol

public enum ClientError: Error, Equatable, Sendable {
    case badEndpoint
    /// The server answered with an error.
    case server(ServerError)
    /// The connection closed or failed; reconnect.
    case disconnected(String)
    /// The server sent something this client can't read.
    case protocolViolation(String)
    /// The server refused an upload's bytes (HTTP status).
    case uploadFailed(Int)
    case downloadFailed(Int)
}

extension ClientError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .badEndpoint: "Invalid server address."
        case let .server(error): "Server error \(error.code.rawValue): \(error.message)"
        case let .disconnected(reason): "Connection failed: \(reason)"
        case let .protocolViolation(detail): "Protocol error: \(detail)"
        case let .uploadFailed(status): "Upload refused (HTTP \(status))."
        case let .downloadFailed(status): "Download refused (HTTP \(status))."

        }
    }
}
