enum ConnectionState: Equatable {
    case connecting
    case connected(hostname: String)
    /// Lost or never reached; the next attempt follows after a backoff, at once on
    /// ``ServerSession/reconnectNow()``, on return to the app or when the network returns.
    case reconnecting(attempt: Int, reason: String)
    /// A failure retrying can't fix (tailnet login or approval, an incompatible server).
    /// No attempts until ``ServerSession/reconnectNow()`` or the tailnet starts running.
    case halted(reason: String)
}

extension ConnectionState {
    /// The server is reached.
    var isConnected: Bool {
        if case .connected = self { true } else { false }
    }
}
