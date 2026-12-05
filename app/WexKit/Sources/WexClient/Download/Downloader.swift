import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import WexProtocol

/// Fetches the bytes of a reserved download (`block.download`) with `GET url?ticket=…`.
public struct Downloader: Sendable {
    public let endpoint: ServerEndpoint

    public init(endpoint: ServerEndpoint) {
        self.endpoint = endpoint
    }

    /// Writes the file to `destination`, replacing anything there.
    public func download(_ reservation: DownloadResult, to destination: URL) async throws {
        guard let path = reservation.url, let ticket = reservation.ticket,
              var components = URLComponents(url: endpoint.baseURL, resolvingAgainstBaseURL: false) else {
            throw ClientError.badEndpoint
        }
        let base = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = base + path
        components.queryItems = [URLQueryItem(name: "ticket", value: ticket)]
        guard let url = components.url else { throw ClientError.badEndpoint }
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if canImport(FoundationNetworking)
        let (data, response) = try await endpoint.session.data(for: URLRequest(url: url))
        try check(response)
        try data.write(to: destination, options: .atomic)
        #else
        let (temporary, response) = try await endpoint.session.download(for: URLRequest(url: url))
        defer { try? fm.removeItem(at: temporary) }
        try check(response)
        _ = try? fm.removeItem(at: destination)
        try fm.moveItem(at: temporary, to: destination)
        #endif
    }

    private func check(_ response: URLResponse) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw ClientError.downloadFailed(status) }
    }
}
