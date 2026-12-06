import SwiftUI
import WexProtocol

extension Activity.State {
    /// Higher needs the user sooner: waiting, failed, working, done, idle.
    var urgency: Int {
        switch self {
        case .blocked: 4
        case .error: 3
        case .working: 2
        case .done: 1
        case .idle: 0
        }
    }

    var color: Color {
        switch self {
        case .blocked: .orange
        case .error: .red
        case .done: .green
        case .working, .idle: .accentColor
        }
    }
}

extension Sequence where Element == BlockInfo {
    /// The most urgent program state among the blocks, idle excluded.
    var mostUrgentState: Activity.State? {
        compactMap(\.activity.state).filter { $0 != .idle }.max { $0.urgency < $1.urgency }
    }
}
