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
///
/// A node that stops answering its status (three polls in a row, or a probe on return to
/// the app) is restarted with a fresh session; one restart runs at a time.
@MainActor
@Observable
final class Tailnet {
    static let defaultHostname = "wex-iphone"

    /// The device's name on the tailnet (a DNS label). Takes effect at the next start.
    var hostname: String = UserDefaults.standard.string(forKey: Tailnet.hostnameKey) ?? Tailnet.defaultHostname {
        didSet { UserDefaults.standard.set(hostname, forKey: Self.hostnameKey) }
    }
    /// The coordination server; empty: Tailscale's. Takes effect at the next start.
    var controlURL: String = UserDefaults.standard.string(forKey: Tailnet.controlURLKey) ?? "" {
        didSet { UserDefaults.standard.set(controlURL, forKey: Self.controlURLKey) }
    }
    private static let hostnameKey = "tailnet.hostname"
    private static let controlURLKey = "tailnet.controlURL"

    /// Whether `name` can be a device name: 1 to 63 lowercase letters, digits and hyphens,
    /// not starting or ending with a hyphen.
    static func isValidHostname(_ name: String) -> Bool {
        guard (1...63).contains(name.count), name.first != "-", name.last != "-" else { return false }
        return name.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") }
    }

    /// Whether `url` can be a control server: empty, or an https address with a host.
    static func isValidControlURL(_ url: String) -> Bool {
        let trimmed = url.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return true }
        guard let parsed = URL(string: trimmed), parsed.scheme == "https", parsed.host() != nil else { return false }
        return true
    }

    private(set) var state: TailnetState = .off {
        didSet {
            if state == .starting, oldValue != .starting { startingSince = .now }
            if state != .starting { startingSince = nil }
        }
    }
    /// When the node began starting, for "still starting after".
    private(set) var startingSince: Date?
    @ObservationIgnored private var isRecovering = false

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
                hostName: Self.isValidHostname(hostname) ? hostname : Self.defaultHostname,
                path: try Self.stateDirectory().path,
                authKey: nil,
                controlURL: Self.isValidControlURL(controlURL) && !controlURL.isEmpty
                    ? controlURL.trimmingCharacters(in: .whitespaces) : kDefaultControlURL,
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

    /// Deletes the node's keys and login, for a new control server. Only while stopped.
    func forgetLogin() {
        guard node == nil, let directory = try? Self.stateDirectory() else { return }
        try? FileManager.default.removeItem(at: directory)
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
            case .needsApproval:
                throw TailnetError.approvalRequired
            case let .failed(message):
                throw TailnetError.failed(message)
            case .off, .starting:
                break
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw TailnetError.timedOut
    }

    /// Back in front: checks the node at once and restarts it if it doesn't answer.
    func resume() {
        guard let node, !isRecovering else { return }
        Task {
            if (try? await Self.status(of: node, within: .seconds(5))) == nil { await recover() }
        }
    }

    private func poll() async {
        var failures = 0
        while !Task.isCancelled, let node {
            do {
                let status = try await Self.status(of: node, within: .seconds(10))
                failures = 0
                switch status.backend {
                case .running:
                    if session == nil { session = try await Self.makeSession(node) }
                    state = .running(name: status.dnsName ?? hostname)
                case .needsLogin:
                    state = status.authURL.map(TailnetState.needsLogin) ?? .starting
                case .needsMachineAuth:
                    state = .needsApproval
                case .noState, .stopped, .starting, .other:
                    state = .starting
                }
            } catch {
                failures += 1
                // Transient while the node starts; a running node that stops answering is stuck.
                if state.isRunning, failures >= 3 {
                    await recover()
                    return
                }
            }
            try? await Task.sleep(for: state.isRunning ? .seconds(10) : .seconds(1))
        }
    }

    /// Closes the node and starts a fresh one; connections pick up the new session.
    private func recover() async {
        guard !isRecovering, node != nil else { return }
        isRecovering = true
        defer { isRecovering = false }
        polling?.cancel()
        polling = nil
        session?.invalidateAndCancel()
        session = nil
        try? await node?.close()
        node = nil
        start()
    }

    /// The node's status, or an error when it fails or takes longer than `limit`.
    private static func status(of node: TailscaleNode, within limit: Duration) async throws -> TailnetStatus {
        try await withThrowingTaskGroup(of: TailnetStatus.self) { group in
            group.addTask { try TailnetStatus(json: try await node.statusJSON()) }
            group.addTask {
                try await Task.sleep(for: limit)
                throw TailnetError.timedOut
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw TailnetError.timedOut }
            return first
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
