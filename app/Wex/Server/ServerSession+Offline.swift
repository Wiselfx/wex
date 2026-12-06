extension ServerSession {
    /// No network path and nothing cached: there is nothing to show but that.
    var isOfflineWithNothing: Bool {
        guard case .reconnecting = state, !isOnline else { return false }
        return sessions.isEmpty && blocks.isEmpty
    }
}
