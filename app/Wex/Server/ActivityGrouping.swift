import SwiftUI

/// How the activity view arranges its rows. Stored in user defaults by raw value.
enum ActivityGrouping: String, CaseIterable, Identifiable {
    /// By program state: waiting, failed, working, done.
    case priority
    /// By session, as the normal list does.
    case session

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .priority: "Priority"
        case .session: "Session"
        }
    }

    var symbol: String {
        switch self {
        case .priority: "list.number"
        case .session: "rectangle.stack"
        }
    }
}
