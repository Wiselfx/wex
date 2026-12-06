/// A server notification. Events say what changed; fetch details with `block.get`.
public enum ServerEvent: Hashable, Sendable {
    case blockCreated(BlockID)
    /// Name, title, working directory, size, process or activity changed.
    case blockUpdated(BlockID)
    /// The program asked for a desktop notification. Untrusted text.
    case blockNotification(BlockID, title: String, body: String)
    case blockBell(BlockID)
    /// Someone (the `wex focus` command, a script) asked for the block to be shown.
    case blockFocus(BlockID)
    case blockExited(BlockID, exitCode: Int32)
    case blockClosed(BlockID)
    case sessionCreated(SessionID)
    /// The last event about the session; its blocks closed with it.
    case sessionDestroyed(SessionID)
    /// Fetch `session.view` when `revision` is above the one held.
    case sessionViewChanged(SessionID, revision: UInt64)
    /// An event this client version doesn't know; ignore it.
    case unknown(String)
}
