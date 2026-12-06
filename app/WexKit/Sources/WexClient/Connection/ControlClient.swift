import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import WexProtocol

/// The control channel: requests, responses and server events, over one WebSocket.
///
/// Events are notify-then-fetch: on ``events`` you learn *that* a block changed, then fetch
/// it with `block.get`. If the connection drops, ``events`` finishes; reconnect and re-list.
/// Events are never dropped on the client side (the server closes a client that falls too
/// far behind). A call that gets no answer within its timeout fails the connection, so a
/// half-dead socket is noticed instead of hanging callers; ``ping(within:)`` checks
/// liveness without a call.
public actor ControlClient {
    public nonisolated let events: AsyncStream<ServerEvent>
    private let eventSink: AsyncStream<ServerEvent>.Continuation
    private let task: URLSessionWebSocketTask
    private var nextID: UInt64 = 1
    private var pending: [UInt64: CheckedContinuation<Data, any Error>] = [:]
    private var receiver: Task<Void, Never>?
    /// Events at or below this `seq` predate `hello` and are already reflected in fetches.
    private var helloSeq: UInt64 = 0
    private var failure: ClientError?

    public init(endpoint: ServerEndpoint) throws(ClientError) {
        guard let url = endpoint.controlURL else { throw .badEndpoint }
        task = endpoint.session.webSocketTask(with: url, protocols: [Wire.controlSubprotocol])
        (events, eventSink) = AsyncStream.makeStream(bufferingPolicy: .unbounded)
    }

    /// Opens the socket and says hello. Throws if the server speaks an incompatible revision.
    public func connect(as client: Software) async throws -> HelloResult {
        task.resume()
        receiver = Task { await self.receiveLoop() }
        let hello = try await call(.hello(Hello(client: client)), returning: HelloResult.self)
        helloSeq = hello.seq
        return hello
    }

    /// How long a call waits for its answer before the connection counts as dead.
    public static let callTimeout: Duration = .seconds(20)

    /// Sends a request and waits for its result.
    public func call<Result: Decodable>(_ call: ControlCall, returning: Result.Type) async throws -> Result {
        if let failure { throw failure }
        let id = nextID
        nextID += 1
        let body = try JSONEncoder().encode(ControlRequest(id: id, call: call))
        let timeout = Task { [weak self] in
            try await Task.sleep(for: Self.callTimeout)
            await self?.timedOut(id, method: call.method)
        }
        defer { timeout.cancel() }
        let message = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, any Error>) in
            // Register before sending so a fast response always finds its caller.
            pending[id] = continuation
            Task { await self.send(String(decoding: body, as: UTF8.self), id: id) }
        }
        do {
            return try ServerMessage.decodeResult(Result.self, from: message)
        } catch {
            throw ClientError.protocolViolation("undecodable \(call.method) result: \(error)")
        }
    }

    /// Round-trips a WebSocket ping; false when it fails or takes longer than `limit`.
    public func ping(within limit: Duration = .seconds(4)) async -> Bool {
        guard failure == nil else { return false }
        let task = task
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                    task.sendPing { error in continuation.resume(returning: error == nil) }
                }
            }
            group.addTask {
                try? await Task.sleep(for: limit)
                return false
            }
            let answered = await group.next() ?? false
            group.cancelAll()
            return answered
        }
    }

    private func timedOut(_ id: UInt64, method: String) {
        guard pending[id] != nil else { return }
        task.cancel(with: .goingAway, reason: nil)
        finish(.disconnected("no answer to \(method) within \(Self.callTimeout)"))
    }

    public func close() {
        task.cancel(with: .normalClosure, reason: nil)
        finish(.disconnected("closed by client"))
    }

    private func send(_ text: String, id: UInt64) async {
        do {
            try await task.send(.string(text))
        } catch {
            pending.removeValue(forKey: id)?.resume(throwing: ClientError.disconnected("\(error)"))
        }
    }

    private func receiveLoop() async {
        while failure == nil {
            let message: URLSessionWebSocketTask.Message
            do {
                message = try await task.receive()
            } catch {
                finish(.disconnected("\(error)"))
                return
            }
            guard case let .string(text) = message else { continue }
            handle(Data(text.utf8))
        }
    }

    private func handle(_ data: Data) {
        let parsed: ServerMessage
        do {
            parsed = try ServerMessage.parse(data)
        } catch {
            finish(.protocolViolation("unreadable control message: \(error)"))
            return
        }
        switch parsed {
        case let .response(id, outcome):
            guard let continuation = pending.removeValue(forKey: id) else { return }
            switch outcome {
            case let .success(raw): continuation.resume(returning: raw)
            case let .failure(error): continuation.resume(throwing: ClientError.server(error))
            }
        case let .event(seq, event):
            if seq > helloSeq { eventSink.yield(event) }
        }
    }

    private func finish(_ error: ClientError) {
        guard failure == nil else { return }
        failure = error
        receiver?.cancel()
        for continuation in pending.values { continuation.resume(throwing: error) }
        pending.removeAll()
        eventSink.finish()
    }
}
