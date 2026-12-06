import WexProtocol

/// Keeps the terminals of recently shown blocks attached, so switching back to a pane or
/// window shows its screen at once instead of re-attaching from a snapshot. Shown terminals
/// are never evicted (one block can show in several windows); beyond ``limit`` hidden ones,
/// the longest hidden is stopped.
@MainActor
final class TerminalCache {
    static let limit = 4

    private var sessions: [BlockID: TerminalSession] = [:]
    /// Hidden blocks, longest hidden first.
    private var hidden: [BlockID] = []
    /// Pages showing each block.
    private var shown: [BlockID: Int] = [:]

    /// The block's terminal, made on first use.
    func session(for block: BlockID, server: ServerSession) -> TerminalSession {
        if let session = sessions[block] { return session }
        let session = TerminalSession(server: server, block: block)
        sessions[block] = session
        return session
    }

    func show(_ block: BlockID) {
        shown[block, default: 0] += 1
        hidden.removeAll { $0 == block }
    }

    /// The block's page went away; its terminal stays attached unless it is over the limit
    /// or the block no longer exists.
    func hide(_ block: BlockID, existing: some Collection<BlockID>) {
        let pages = (shown[block] ?? 1) - 1
        shown[block] = pages > 0 ? pages : nil
        guard pages <= 0 else { return }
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
        shown = [:]
    }

    private func stop(_ block: BlockID) {
        hidden.removeAll { $0 == block }
        sessions.removeValue(forKey: block)?.stop()
    }
}
