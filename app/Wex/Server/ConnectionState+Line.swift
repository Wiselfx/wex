import SwiftUI

extension ConnectionState {
    /// The line under a host's name while it is not connected; nil when connected.
    var statusLine: Text? {
        switch self {
        case .connecting: Text("Connecting")
        case let .reconnecting(attempt, _): Text("Reconnecting, attempt \(attempt)")
        case let .halted(reason): Text(verbatim: reason)
        case .connected: nil
        }
    }

    /// A connection is being made: the first or a repeat.
    var isConnecting: Bool {
        switch self {
        case .connecting, .reconnecting: true
        case .connected, .halted: false
        }
    }
}
