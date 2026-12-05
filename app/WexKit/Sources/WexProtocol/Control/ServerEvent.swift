/// A server notification. Events say what changed; fetch details with `block.get`.
public enum ServerEvent: Hashable, Sendable {
    case blockCreated(BlockID)
    /// Title, working directory or size changed.
    case blockUpdated(BlockID)
    case blockExited(BlockID, exitCode: Int32)
    case blockClosed(BlockID)
    /// An event this client version doesn't know; ignore it.
    case unknown(String)
}
