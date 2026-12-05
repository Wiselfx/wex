public enum BlockLinkState: Equatable, Sendable {
    case connecting
    /// Streaming; the mirror is current.
    case live
    /// The connection dropped; retrying (the last screen stays visible meanwhile).
    case reconnecting(attempt: Int, lastError: String)
    case exited(code: Int32)
    /// The block no longer exists on the server.
    case closed
}
