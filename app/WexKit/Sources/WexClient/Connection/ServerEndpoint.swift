import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import WexProtocol

/// A Wex server address and the URLSession that reaches it.
///
/// `baseURL`: e.g. `http://wex.tail1234.ts.net` (`wex-server --tailnet wex`) or
/// `http://127.0.0.1:7650`. `session`: `.shared`, or a session routed through an in-app
/// tailnet node. Every connection to the server uses `session`.
public struct ServerEndpoint: Hashable, Sendable {
    public let baseURL: URL
    public let session: URLSession

    public init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    var controlURL: URL? { webSocketURL(path: Wire.controlPath) }

    func dataURL(for attach: AttachResult) -> URL? {
        webSocketURL(path: attach.path, query: [URLQueryItem(name: "ticket", value: attach.ticket)])
    }

    /// `host`: a machine the server reaches; nil: the server's loopback.
    func tunnelURL(port: UInt16, host: String? = nil) -> URL? {
        var query = [URLQueryItem(name: "port", value: String(port))]
        if let host, !host.isEmpty { query.append(URLQueryItem(name: "host", value: host)) }
        return webSocketURL(path: Wire.tunnelPath, query: query)
    }

    private func webSocketURL(path: String, query: [URLQueryItem] = []) -> URL? {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { return nil }
        switch components.scheme?.lowercased() {
        case "http", "ws": components.scheme = "ws"
        case "https", "wss": components.scheme = "wss"
        default: return nil
        }
        let base = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = base + path
        components.queryItems = query.isEmpty ? nil : query
        return components.url
    }
}
