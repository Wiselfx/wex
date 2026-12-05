import Foundation
import Observation
import TailscaleKit
import WexClient

/// The app's own tailnet node: TailscaleKit, libtailscale at the server's pin
/// (`tailscale.pin`). A device of its own on the tailnet; no system VPN profile.
///
/// Started on first use, and at launch once enabled. Login state is polled from the node's
/// status. Connections to tailnet hosts use ``connectedSession()``, a URLSession routed
/// through the node's SOCKS5 loopback proxy.
@MainActor
@Observable
final class Tailnet {
    static let hostname = "wex-iphone"

    private(set) var state: TailnetState = .off

    @ObservationIgnored private var node: TailscaleNode?
    @ObservationIgnored private var session: URLSession?
    @ObservationIgnored private var polling: Task<Void, Never>?

    private static let enabledKey = "tailnet.enabled"

    init() {
        if UserDefaults.standard.bool(forKey: Self.enabledKey) { start() }
    }

    func start() {
        guard node == nil else { return }
        UserDefaults.standard.set(true, forKey: Self.enabledKey)
        state = .starting
        do {
            let configuration = Configuration(
                hostName: Self.hostname,
                path: try Self.stateDirectory().path,
                authKey: nil,
                controlURL: kDefaultControlURL,
                ephemeral: false
            )
            node = try TailscaleNode(config: configuration, logger: nil)
        } catch {
            state = .failed(String(describing: error))
            return
        }
        polling = Task { [weak self] in await self?.poll() }
    }

    func stop() async {
        UserDefaults.standard.set(false, forKey: Self.enabledKey)
        polling?.cancel()
        polling = nil
        session?.invalidateAndCancel()
        session = nil
        try? await node?.close()
        node = nil
        state = .off
    }

    /// A URLSession through the node. Starts the node if needed and waits up to 20 s for it.
    func connectedSession() async throws -> URLSession {
        start()
        let deadline = ContinuousClock.now + .seconds(20)
        while ContinuousClock.now < deadline {
            switch state {
            case .running:
                if let session { return session }
            case .needsLogin:
                throw TailnetError.loginRequired
            case let .failed(message):
                throw TailnetError.failed(message)
            case .off, .starting:
                break
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw TailnetError.timedOut
    }

    private func poll() async {
        while !Task.isCancelled, let node {
            do {
                let status = try TailnetStatus(json: try await node.statusJSON())
                switch status.backend {
                case .running:
                    if session == nil { session = try await Self.makeSession(node) }
                    state = .running(name: status.dnsName ?? Self.hostname)
                case .needsLogin, .needsMachineAuth:
                    state = status.authURL.map(TailnetState.needsLogin) ?? .starting
                default:
                    if !state.isRunning { state = .starting }
                }
            } catch {
                // Transient while the node starts; the next poll retries.
            }
            try? await Task.sleep(for: state.isRunning ? .seconds(10) : .seconds(1))
        }
    }

    /// Nonisolated: the proxy configuration is not Sendable; only the session leaves.
    nonisolated private static func makeSession(_ node: TailscaleNode) async throws -> URLSession {
        let (configuration, _) = try await URLSessionConfiguration.tailscaleSession(node)
        return URLSession(configuration: configuration)
    }

    private static func stateDirectory() throws -> URL {
        let directory = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "tailnet", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
