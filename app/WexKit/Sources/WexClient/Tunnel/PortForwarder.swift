#if canImport(Network)
import Foundation
import Network

/// Serves a server port on this device's loopback: each connection accepted on
/// `127.0.0.1:localPort` is carried to `remotePort` on the server's loopback, or on
/// `remoteHost` as the server reaches it, by its own ``TunnelSocket``. The same port number
/// is used locally when it is free.
///
/// The system can end the listener while the app is suspended; ``resume()`` listens again,
/// on the same local port when it is still free.
public final class PortForwarder: @unchecked Sendable {
    public let remotePort: UInt16
    public let remoteHost: String?
    private let endpoint: ServerEndpoint
    private let queue = DispatchQueue(label: "wex.port-forwarder")
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    /// Touched on `queue` only.
    private var localPort: UInt16?
    private var isListening = false

    public init(endpoint: ServerEndpoint, remotePort: UInt16, remoteHost: String? = nil) {
        self.endpoint = endpoint
        self.remotePort = remotePort
        self.remoteHost = remoteHost
    }

    /// Starts listening; returns the local port.
    public func start() async throws -> UInt16 {
        do {
            return try await listen(on: NWEndpoint.Port(rawValue: remotePort) ?? .any)
        } catch {
            return try await listen(on: .any)
        }
    }

    /// Listens again if the listener ended; returns the local port, which can differ when
    /// the old one was taken meanwhile.
    public func resume() async throws -> UInt16 {
        let (alive, port) = queue.sync { (isListening, localPort) }
        if alive, let port { return port }
        do {
            return try await listen(on: NWEndpoint.Port(rawValue: port ?? remotePort) ?? .any)
        } catch {
            return try await listen(on: .any)
        }
    }

    public func stop() {
        queue.async { [self] in
            isListening = false
            listener?.cancel()
            listener = nil
            for connection in connections.values { connection.cancel() }
            connections.removeAll()
        }
    }

    private func listen(on port: NWEndpoint.Port) async throws -> UInt16 {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        return try await withCheckedThrowingContinuation { continuation in
            let once = Once()
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    guard once.claim() else { return }
                    let local = listener.port?.rawValue ?? port.rawValue
                    self?.listener = listener
                    self?.localPort = local
                    self?.isListening = true
                    continuation.resume(returning: local)
                case let .failed(error):
                    listener.cancel()
                    if self?.listener === listener { self?.isListening = false }
                    guard once.claim() else { return }
                    continuation.resume(throwing: error)
                case .cancelled:
                    if self?.listener === listener { self?.isListening = false }
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    private func accept(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .cancelled, .failed:
                self?.queue.async { self?.connections[id] = nil }
            default:
                break
            }
        }
        connection.start(queue: queue)
        let endpoint = endpoint
        let port = remotePort
        let host = remoteHost
        Task {
            guard let tunnel = try? TunnelSocket(endpoint: endpoint, port: port, host: host) else {
                connection.cancel()
                return
            }
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await Self.copy(from: connection, to: tunnel) }
                group.addTask { await Self.copy(from: tunnel, to: connection) }
                await group.next()
                // One direction ended: give the other a moment to drain, then end both.
                try? await Task.sleep(for: .seconds(5))
                group.cancelAll()
            }
            tunnel.close()
            connection.cancel()
        }
    }

    private static func copy(from connection: NWConnection, to tunnel: TunnelSocket) async {
        while !Task.isCancelled {
            let chunk: (Data?, Bool) = await withCheckedContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, complete, error in
                    continuation.resume(returning: (data, complete || error != nil))
                }
            }
            if let data = chunk.0, !data.isEmpty {
                guard (try? await tunnel.send(data)) != nil else { return }
            }
            if chunk.1 { return }
        }
    }

    private static func copy(from tunnel: TunnelSocket, to connection: NWConnection) async {
        while !Task.isCancelled {
            guard let data = try? await tunnel.receive() else {
                connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .idempotent)
                return
            }
            let sent: Bool = await withCheckedContinuation { continuation in
                connection.send(content: data, completion: .contentProcessed { error in
                    continuation.resume(returning: error == nil)
                })
            }
            if !sent { return }
        }
    }
}

/// True the first time only, from any thread.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.withLock {
            defer { claimed = true }
            return !claimed
        }
    }
}
#endif
