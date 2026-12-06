import SwiftUI

/// Why a searched or activity-filtered list shows no rows, so it never stands blank. The
/// search comes first, then the activity filter.
enum FilteredEmptyReason: Equatable {
    case noMatches
    case noActivity

    /// The reason for a list with no rows; nil when it has rows or nothing filters it.
    init?(hasRows: Bool, isSearching: Bool, isOnlyActivity: Bool) {
        guard !hasRows else { return nil }
        if isSearching {
            self = .noMatches
        } else if isOnlyActivity {
            self = .noActivity
        } else {
            return nil
        }
    }

    var text: LocalizedStringKey {
        switch self {
        case .noMatches: "No matches"
        case .noActivity: "No program is reporting activity"
        }
    }
}
