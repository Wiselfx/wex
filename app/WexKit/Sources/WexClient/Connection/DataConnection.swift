import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import WexProtocol

/// One attached block's data socket: server frames in, input and resizes out.
public actor DataConnection {
    /// Frames in arrival order; finishes (or throws) when the socket closes.
    public nonisolated let frames: AsyncThrowingStream<ServerFrame, any Error>
    private let sink: AsyncThrowingStream<ServerFrame, any Error>.Continuation
    private let task: URLSessionWebSocketTask
    private var receiver: Task<Void, Never>?

    /// Opens the data socket for a ticket from `block.attach`.
    public init(endpoint: ServerEndpoint, attach: AttachResult, session: URLSession = .shared) throws(ClientError) {
        guard let url = endpoint.dataURL(for: attach) else { throw .badEndpoint }
        task = session.webSocketTask(with: url, protocols: [Wire.dataSubprotocol])
        (frames, sink) = AsyncThrowingStream.makeStream(bufferingPolicy: .unbounded)
    }

    public func start() {
        guard receiver == nil else { return }
        task.resume()
        receiver = Task { await self.receiveLoop() }
    }

    public func send(_ frame: ClientFrame) async throws {
        do {
            try await task.send(.data(Data(frame.encoded)))
        } catch {
            throw ClientError.disconnected("\(error)")
        }
    }

    /// Round-trips a WebSocket ping, so a dead connection (e.g. after a network change) is
    /// noticed in seconds rather than after a TCP timeout.
    public func ping() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            task.sendPing { error in
                if let error {
                    continuation.resume(throwing: ClientError.disconnected("\(error)"))
                } else {
                    continuation.resume()
                }
            }
        }
    }

    public func close() {
        task.cancel(with: .normalClosure, reason: nil)
        receiver?.cancel()
        sink.finish()
    }

    private func receiveLoop() async {
        while !Task.isCancelled {
            let message: URLSessionWebSocketTask.Message
            do {
                message = try await task.receive()
            } catch {
                sink.finish(throwing: ClientError.disconnected("\(error)"))
                return
            }
            guard case let .data(data) = message else { continue }
            do {
                sink.yield(try ServerFrame(decoding: [UInt8](data)))
            } catch {
                sink.finish(throwing: ClientError.protocolViolation("bad data frame: \(error)"))
                task.cancel(with: .protocolError, reason: nil)
                return
            }
        }
    }
}
