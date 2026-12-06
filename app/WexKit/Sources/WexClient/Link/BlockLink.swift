import Foundation
import WexProtocol

/// Keeps a ``BlockMirror`` attached to its server block through network drops.
///
/// ``run(size:)`` attaches at the given size, applies frames, and on any disconnect retries
/// with backoff (0.25 s doubling to 5 s, less up to a fifth at random so many links don't
/// retry in step), re-attaching for a fresh snapshot. The previous screen stays visible
/// until the new snapshot is ready, so a reconnect looks instant.
///
/// Input goes out in order through one queue. Input sent while the link is down waits in
/// the queue and goes out once the block is live again; nothing typed is dropped.
/// Heartbeat pings detect dead connections quickly; call ``reconnectNow()`` when the app
/// returns to the foreground to skip any remaining backoff.
@MainActor
public final class BlockLink {
    public let mirror = BlockMirror()
    public private(set) var state: BlockLinkState = .connecting {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    /// Called after frames change the mirror.
    public var onChanges: ((BlockMirrorChanges) -> Void)?
    public var onStateChange: ((BlockLinkState) -> Void)?

    public typealias Attach = @MainActor (TerminalSize) async throws -> AttachResult

    /// Read on every attach: the server session can rebuild it (a new tailnet session).
    private let endpoint: @MainActor () -> ServerEndpoint
    private let attach: Attach
    private let heartbeat: Duration
    private var size = TerminalSize(cols: 80, rows: 24, cellWidthPx: 0, cellHeightPx: 0)
    private var data: DataConnection?
    private var awaitingResync = false
    private var wakeUp: AsyncStream<Void>.Continuation?
    /// Input not yet sent, oldest first.
    private var outbox: [[UInt8]] = []
    private var outboxBytes = 0
    private var isFlushing = false
    /// Queued input beyond this is dropped (oldest first) rather than held without bound.
    public static let outboxLimit = 1 << 20

    /// Input waiting for the link to come back.
    public var hasPendingInput: Bool { !outbox.isEmpty }

    public convenience init(endpoint: ServerEndpoint, heartbeat: Duration = .seconds(5), attach: @escaping Attach) {
        self.init(endpoint: { endpoint }, heartbeat: heartbeat, attach: attach)
    }

    public init(endpoint: @escaping @MainActor () -> ServerEndpoint, heartbeat: Duration = .seconds(5), attach: @escaping Attach) {
        self.endpoint = endpoint
        self.heartbeat = heartbeat
        self.attach = attach
    }

    /// Attaches at `size` (the client's grid, so history streams at the right width) and
    /// stays attached until the block exits or closes, or the task is cancelled.
    public func run(size: TerminalSize) async {
        self.size = size
        var attempt = 0
        while !Task.isCancelled {
            let outcome = await connectOnce(onLive: { attempt = 0 })
            switch outcome {
            case .finished:
                return
            case let .dropped(reason):
                attempt += 1
                state = .reconnecting(attempt: attempt, lastError: reason)
                await backoff(attempt: attempt)
            }
        }
    }

    public func send(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        outbox.append(bytes)
        outboxBytes += bytes.count
        while outboxBytes > Self.outboxLimit, outbox.count > 1 {
            outboxBytes -= outbox.removeFirst().count
        }
        flush()
    }

    /// Sends queued input in order while connected; stops at the first failure, keeping the
    /// rest for the next connection.
    private func flush() {
        guard !isFlushing, data != nil, !outbox.isEmpty else { return }
        isFlushing = true
        Task {
            defer { isFlushing = false }
            while let data, let bytes = outbox.first {
                do {
                    try await data.send(.input(bytes))
                } catch {
                    return
                }
                // The queue may have been trimmed meanwhile; drop only what was sent.
                if outbox.first == bytes {
                    outbox.removeFirst()
                    outboxBytes -= bytes.count
                }
            }
        }
    }

    /// The client's grid changed. Applied now if connected, and used for every later attach.
    public func resize(to newSize: TerminalSize) {
        guard newSize != size else { return }
        size = newSize
        guard let data else { return }
        Task {
            try? await data.send(.resize(
                cols: newSize.cols, rows: newSize.rows,
                cellWidthPx: newSize.cellWidthPx, cellHeightPx: newSize.cellHeightPx
            ))
        }
    }

    /// Skips the remaining backoff, e.g. when the app becomes active again.
    public func reconnectNow() {
        wakeUp?.yield()
    }

    /// Drops the current connection as a network failure would (for tests).
    func dropConnection() async {
        await data?.close()
    }

    // MARK: Connection

    private enum Outcome {
        case finished
        case dropped(String)
    }

    private func connectOnce(onLive: () -> Void) async -> Outcome {
        let connection: DataConnection
        do {
            let ticket = try await attach(size)
            connection = try DataConnection(endpoint: endpoint(), attach: ticket)
        } catch let ClientError.server(error) where error.code == .notFound {
            state = .closed
            return .finished
        } catch {
            return .dropped(String(describing: error))
        }
        data = connection
        awaitingResync = false
        await connection.start()
        let pings = Task { [heartbeat] in
            while !Task.isCancelled {
                try? await Task.sleep(for: heartbeat)
                guard !Task.isCancelled else { return }
                // A ping that fails, or takes longer than a heartbeat, means a dead socket.
                let answered = await withTaskGroup(of: Bool.self) { group in
                    group.addTask { (try? await connection.ping()) != nil }
                    group.addTask {
                        try? await Task.sleep(for: heartbeat)
                        return false
                    }
                    let first = await group.next() ?? false
                    group.cancelAll()
                    return first
                }
                if !answered {
                    await connection.close()
                    return
                }
            }
        }
        let outcome = await stream(connection, onLive: onLive)
        pings.cancel()
        data = nil
        await connection.close()
        return outcome
    }

    private func stream(_ connection: DataConnection, onLive: () -> Void) async -> Outcome {
        do {
            for try await frame in connection.frames {
                await apply(frame, via: connection)
                if state == .live {
                    onLive()
                    flush()
                }
                // An exited block stays on the server until closed; nothing more will come.
                if case .exited = state { return .finished }
            }
        } catch {
            return .dropped(String(describing: error))
        }
        // Ends without an error when the socket closes or the task is cancelled.
        return Task.isCancelled ? .finished : .dropped("connection closed")
    }

    private func apply(_ frame: ServerFrame, via connection: DataConnection) async {
        if case .snapshotBegin = frame { awaitingResync = false }
        var changes: BlockMirrorChanges = []
        do {
            changes = try mirror.apply(frame)
            if changes.contains(.resyncNeeded) { await resync(via: connection) }
        } catch {
            // Frames until the new snapshot begins are expected to fail too; ask once.
            await resync(via: connection)
        }
        if let code = mirror.exitCode {
            state = .exited(code: code)
        } else if mirror.terminal != nil, !awaitingResync {
            state = .live
        }
        if !changes.isEmpty { onChanges?(changes) }
    }

    private func resync(via connection: DataConnection) async {
        guard !awaitingResync else { return }
        awaitingResync = true
        try? await connection.send(.resync)
    }

    private func backoff(attempt: Int) async {
        let delay = Duration.milliseconds(min(250 << min(attempt - 1, 5), 5_000)) * Double.random(in: 0.8...1.0)
        let (wake, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        wakeUp = continuation
        defer { wakeUp = nil }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { try? await Task.sleep(for: delay) }
            group.addTask {
                for await _ in wake { return }
            }
            await group.next()
            group.cancelAll()
            continuation.finish()
        }
    }
}
