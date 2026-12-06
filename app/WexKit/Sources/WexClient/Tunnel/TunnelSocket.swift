import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import WexProtocol

/// One TCP connection to a port on the server's loopback, or on a machine the server
/// reaches, over `GET /api/tunnel?port=N[&host=H]`: bytes in, bytes out.
public final class TunnelSocket: Sendable {
    private let task: URLSessionWebSocketTask

    public init(endpoint: ServerEndpoint, port: UInt16, host: String? = nil) throws {
        guard let url = endpoint.tunnelURL(port: port, host: host) else { throw ClientError.badEndpoint }
        task = endpoint.session.webSocketTask(with: url, protocols: [Wire.tunnelSubprotocol])
        task.maximumMessageSize = 1 << 20
        task.resume()
    }

    public func send(_ bytes: Data) async throws {
        try await task.send(.data(bytes))
    }

    /// The next bytes from the server, or nil once the TCP peer closed.
    public func receive() async throws -> Data? {
        do {
            switch try await task.receive() {
            case let .data(bytes): return bytes
            case let .string(text): return Data(text.utf8)
            @unknown default: return Data()
            }
        } catch {
            if task.closeCode != .invalid { return nil }
            throw error
        }
    }

    public func close() {
        task.cancel(with: .normalClosure, reason: nil)
    }
}
