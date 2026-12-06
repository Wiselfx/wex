import SwiftUI

/// What narrows the home list: the search, the sort, and the activity view with its options.
struct ListScope: Equatable {
    /// The search text without surrounding white space; empty: no search.
    var needle = ""
    var sortsByActivity = true
    /// The activity view in place of the sessions.
    var onlyActivity = false
    var grouping = ActivityGrouping.priority
    /// Idle terminals get a group of their own in the activity view.
    var showsIdle = false

    var isSearching: Bool { !needle.isEmpty }

    /// The same scope without the search.
    var unsearched: ListScope {
        var scope = self
        scope.needle = ""
        return scope
    }
}
