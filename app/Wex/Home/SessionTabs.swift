import SwiftUI
import WexProtocol

/// What a session's card holds in the normal view: its tabs, or one row that says why there
/// are none.
struct SessionTabs: View {
    let item: SessionView
    let listing: SessionListing
    let session: ServerSession
    let trays: SwipeTrayController

    @Environment(HomeCommands.self) private var commands

    var body: some View {
        let entries = listing.entries(of: item)
        if entries.isEmpty {
            CardRow(position: 0, count: 1) {
                SessionStateRow(kind: stateKind, retry: retry, onTimeout: timeOut)
            }
        } else {
            TabCard(entries: entries, item: item, session: session, trays: trays)
        }
    }

    private var key: SessionKey {
        SessionKey(host: session.host.id, session: item.id)
    }

    /// Loading while the session has windows whose terminals have not arrived; empty when it has none.
    private var stateKind: SessionStateRow.Kind {
        if commands.failedLoads.contains(key) { .failed } else if item.windows.isEmpty { .empty } else { .loading }
    }

    private func retry() {
        commands.reload(item, on: session)
    }

    private func timeOut() {
        commands.markLoadFailed(key)
    }
}
