import Foundation
import WexClient
import WexProtocol

/// Creating calls that survive a dropped link. Each request carries a fresh idempotency key;
/// when the link drops or times out before the answer, the same request is sent once more
/// after the link comes back, and the server returns the first call's result instead of
/// creating twice.
extension ServerSession {
    /// How long a create waits for the link to return before giving up.
    static let createRetryWindow: Duration = .seconds(10)

    func create<Result: Decodable & Sendable>(
        _ call: (_ key: String) -> ControlCall, returning: Result.Type
    ) async throws -> Result {
        let key = UUID().uuidString
        let request = call(key)
        do {
            return try await requireControl().call(request, returning: Result.self)
        } catch ClientError.disconnected {
            let control = try await reconnectedControl()
            return try await control.call(request, returning: Result.self)
        }
    }

    /// The control link once it is live again, polled every 100 ms.
    private func reconnectedControl() async throws -> ControlClient {
        let deadline = ContinuousClock.now + Self.createRetryWindow
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if case .connected = state, let control = try? requireControl() { return control }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw ClientError.disconnected("not reconnected within \(Self.createRetryWindow)")
    }
}
