import WexProtocol

public enum ClientError: Error, Equatable, Sendable {
    case badEndpoint
    /// The server answered with an error.
    case server(ServerError)
    /// The connection closed or failed; reconnect.
    case disconnected(String)
    /// The server sent something this client can't read.
    case protocolViolation(String)
}
