import SwiftUI

/// Why the host list shows no rows although servers are saved. The search comes first, then
/// the switches, then the online filter.
enum HostEmptyReason: Equatable {
    case noMatches
    case noneSelected
    case allOffline
    case selectedOffline

    /// The reason for a list with no rows; nil when it has rows.
    init?(hasRows: Bool, isSearching: Bool, isNoneSelected: Bool, isOnlineOnly: Bool, isAllSelected: Bool) {
        guard !hasRows else { return nil }
        if isSearching {
            self = .noMatches
        } else if isNoneSelected {
            self = .noneSelected
        } else if isOnlineOnly {
            self = isAllSelected ? .allOffline : .selectedOffline
        } else {
            return nil
        }
    }

    var text: LocalizedStringKey {
        switch self {
        case .noMatches: "No matches"
        case .noneSelected: "No hosts are selected"
        case .allOffline: "All hosts are offline"
        case .selectedOffline: "The selected hosts are offline"
        }
    }
}
