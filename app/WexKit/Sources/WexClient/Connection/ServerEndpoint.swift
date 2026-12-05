import Foundation
import WexProtocol

/// Where a Wex server is reachable, e.g. `https://box.tailnet.ts.net` (via `tailscale serve`)
/// or `http://127.0.0.1:7650`.
public struct ServerEndpoint: Hashable, Sendable {
    public let baseURL: URL

    public init(baseURL: URL) {
        self.baseURL = baseURL
    }

    var controlURL: URL? { webSocketURL(path: Wire.controlPath) }

    func dataURL(for attach: AttachResult) -> URL? {
        webSocketURL(path: attach.path, query: [URLQueryItem(name: "ticket", value: attach.ticket)])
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
