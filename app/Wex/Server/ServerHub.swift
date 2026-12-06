import Observation
import SwiftUI

/// One ``ServerSession`` per saved server, connected while the app runs, whichever screen is
/// shown: activity, notifications and the badge cover every server, and port forwards
/// outlive navigation. A server whose saved details change gets a fresh session.
@MainActor
@Observable
final class ServerHub {
    private(set) var sessions: [UUID: ServerSession] = [:]
    @ObservationIgnored private var runs: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var tailnet: Tailnet?

    /// Starts sessions for new or changed servers and stops those of removed ones.
    func sync(_ hosts: [SavedHost], tailnet: Tailnet) {
        self.tailnet = tailnet
        let wanted = Dictionary(uniqueKeysWithValues: hosts.map { ($0.id, $0) })
        for (id, session) in sessions where wanted[id] != session.host {
            stop(id)
        }
        for host in hosts where sessions[host.id] == nil {
            let session = ServerSession(host: host)
            sessions[host.id] = session
            runs[host.id] = Task { await session.run(tailnet: tailnet) }
        }
    }

    func session(for host: SavedHost) -> ServerSession? {
        sessions[host.id]
    }

    /// Back in front: every session probes its link and re-listens for its forwards.
    func resume() {
        for session in sessions.values {
            session.terminals.resume()
            Task {
                await session.checkAlive()
                await session.resumeForwarding()
            }
        }
    }

    /// Every server tries now: the tailnet started running, which may lift a halt.
    func reconnectNow() {
        sessions.values.forEach { $0.reconnectNow() }
    }

    private func stop(_ id: UUID) {
        runs.removeValue(forKey: id)?.cancel()
        sessions.removeValue(forKey: id)?.terminals.stopAll()
        ActivityNotifier.shared.updateBadge([], host: id)
    }
}
