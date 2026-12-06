import SwiftUI

/// Why a searched or activity-filtered list shows no rows, so it never stands blank. The
/// search comes first, then an unreachable server, then the activity filter.
enum FilteredEmptyReason: Equatable {
    case noMatches
    case offline
    case noActivity

    /// The reason for a list with no rows; nil when it has rows or nothing filters it.
    init?(hasRows: Bool, isSearching: Bool, isOnlyActivity: Bool, isOffline: Bool) {
        guard !hasRows else { return nil }
        if isSearching {
            self = .noMatches
        } else if isOnlyActivity {
            self = isOffline ? .offline : .noActivity
        } else {
            return nil
        }
    }

    var text: LocalizedStringKey {
        switch self {
        case .noMatches: "No matches"
        case .offline: "The server is offline"
        case .noActivity: "No program is reporting activity"
        }
    }
}
