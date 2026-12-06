import WexProtocol

/// Keeps the terminals of recently shown blocks attached, so switching back to a pane or
/// window shows its screen at once instead of re-attaching from a snapshot. Shown terminals
/// are never evicted; beyond ``limit`` hidden ones, the longest hidden is stopped.
@MainActor
final class TerminalCache {
    static let limit = 4

    private var sessions: [BlockID: TerminalSession] = [:]
    /// Hidden blocks, longest hidden first.
    private var hidden: [BlockID] = []
    private var shown: Set<BlockID> = []

    /// The block's terminal, made on first use.
    func session(for block: BlockID, server: ServerSession) -> TerminalSession {
        if let session = sessions[block] { return session }
        let session = TerminalSession(server: server, block: block)
        sessions[block] = session
        return session
    }

    func show(_ block: BlockID) {
        shown.insert(block)
        hidden.removeAll { $0 == block }
    }

    /// The block's page went away; its terminal stays attached unless it is over the limit
    /// or the block no longer exists.
    func hide(_ block: BlockID, existing: some Collection<BlockID>) {
        shown.remove(block)
        hidden.removeAll { $0 == block }
        hidden.append(block)
        for gone in hidden where !existing.contains(gone) { stop(gone) }
        while hidden.count > Self.limit { stop(hidden[0]) }
    }

    /// Back in front: every kept terminal reconnects now rather than after backoff.
    func resume() {
        sessions.values.forEach { $0.resume() }
    }

    func stopAll() {
        sessions.values.forEach { $0.stop() }
        sessions = [:]
        hidden = []
        shown = []
    }

    private func stop(_ block: BlockID) {
        hidden.removeAll { $0 == block }
        sessions.removeValue(forKey: block)?.stop()
    }
}
