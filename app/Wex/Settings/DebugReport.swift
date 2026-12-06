import UIKit

/// Plain text for a bug report: the app, the system, the tailnet node, and each server's
/// connection with its measurements. Copied by Settings > About > Copy Debug Info.
@MainActor
enum DebugReport {
    static func text(servers: [ServerSession], tailnet: Tailnet, settings: TerminalSettings) -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        var lines = [
            "Wex \(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))",
            "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion), \(machine)",
            "Animation \(settings.animationStyle), font \(settings.fontFamily.name) \(settings.fontSize.formatted())",
            "Tailnet \(describe(tailnet.state))",
        ]
        for server in servers.sorted(by: { $0.host.name < $1.host.name }) {
            let d = server.diagnostics
            lines.append("")
            lines.append("Server \(server.host.name): \(server.host.url.absoluteString) via \(server.host.viaTailnet ? "tailnet" : "direct")")
            lines.append("  state \(describe(server.state)), network \(d.path)")
            if let version = d.serverVersion { lines.append("  server \(version), API \(d.apiRevision.map(String.init) ?? "?")") }
            lines.append("  round trip median \(ms(d.median)), worst \(ms(d.worst)); links lost \(d.losses)")
            if let failure = d.lastFailure {
                lines.append("  last failure \(failure.at.formatted(.iso8601)): \(failure.reason)")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// The hardware model identifier (`iPhone18,1`).
    private static var machine: String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    private static func ms(_ duration: Duration?) -> String {
        guard let duration else { return "–" }
        return "\(Int((Double(duration.components.attoseconds) / 1e15 + Double(duration.components.seconds) * 1000).rounded())) ms"
    }

    private static func describe(_ state: ConnectionState) -> String {
        switch state {
        case .connecting: "connecting"
        case .connected: "connected"
        case let .reconnecting(attempt, reason): "reconnecting (attempt \(attempt): \(reason))"
        case let .halted(reason): "halted (\(reason))"
        }
    }

    private static func describe(_ state: TailnetState) -> String {
        switch state {
        case .off: "off"
        case .starting: "starting"
        case .needsLogin: "needs login"
        case .needsApproval: "needs approval"
        case let .running(name): "running as \(name)"
        case let .failed(reason): "failed (\(reason))"
        }
    }
}
