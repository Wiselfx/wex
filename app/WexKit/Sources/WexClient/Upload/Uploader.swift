import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import WexProtocol

/// Sends the bytes of a reserved upload (`block.upload`) with `PUT url?ticket=…`.
public struct Uploader: Sendable {
    public let endpoint: ServerEndpoint

    public init(endpoint: ServerEndpoint) {
        self.endpoint = endpoint
    }

    /// Uploads `file`, which must have exactly the reserved size. `progress` gets the
    /// fraction sent, from 0 to 1.
    public func upload(
        _ file: URL,
        to reservation: UploadResult,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws {
        guard var components = URLComponents(url: endpoint.baseURL, resolvingAgainstBaseURL: false) else {
            throw ClientError.badEndpoint
        }
        let base = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = base + reservation.url
        components.queryItems = [URLQueryItem(name: "ticket", value: reservation.ticket)]
        guard let url = components.url else { throw ClientError.badEndpoint }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        #if canImport(FoundationNetworking)
        // swift-corelibs-foundation traps in upload(for:fromFile:); Linux runs tests only.
        let (_, response) = try await endpoint.session.upload(for: request, from: try Data(contentsOf: file))
        #else
        let (_, response) = try await endpoint.session.upload(
            for: request, fromFile: file, delegate: ProgressDelegate(progress)
        )
        #endif
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 204 else { throw ClientError.uploadFailed(status) }
        progress(1)
    }
}

#if !canImport(FoundationNetworking)
private final class ProgressDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    private let report: @Sendable (Double) -> Void

    init(_ report: @escaping @Sendable (Double) -> Void) {
        self.report = report
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64, totalBytesExpectedToSend: Int64
    ) {
        guard totalBytesExpectedToSend > 0 else { return }
        report(Double(totalBytesSent) / Double(totalBytesExpectedToSend))
    }
}
#endif
