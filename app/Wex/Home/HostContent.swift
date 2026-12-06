import SwiftUI
import WexProtocol

/// What a connected or connecting host shows under its header: a note after a restart, then
/// a card per session and one for the terminals in no window, or, in the activity view, its
/// cards of activity.
struct HostContent: View {
    let host: SavedHost
    let session: ServerSession
    let scope: ListScope
    let trays: SwipeTrayController
    let space: Namespace.ID

    @Environment(HomeCommands.self) private var commands

    var body: some View {
        let listing = SessionListing(session: session, scope: scope)
        VStack(spacing: 0) {
            if let restartedAt = session.restartedAt, session.state.isConnected {
                RestartNotice(restartedAt: restartedAt) { session.restartedAt = nil }
            }
            if scope.onlyActivity {
                HostActivity(host: host.id, session: session, listing: listing, trays: trays, space: space)
            } else {
                sessions(listing)
            }
        }
        .animation(Motion.moving(Motion.fold), value: session.sessions.map(\.id))
    }

    @ViewBuilder private func sessions(_ listing: SessionListing) -> some View {
        let shown = session.sessions.filter { !scope.isSearching || !listing.windows(of: $0).isEmpty }
        ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
            SessionSection(item: item, session: session, isFirst: index == 0, isSearching: scope.isSearching) {
                SessionTabs(item: item, listing: listing, session: session, trays: trays)
            }
        }
        let detached = listing.detached
        if !detached.isEmpty {
            DetachedSection(showsTitle: !session.sessions.isEmpty) {
                TabCard(
                    entries: detached.map { TabEntry(block: $0, window: nil, panes: 1) },
                    item: nil, session: session, trays: trays
                )
            }
        }
        if session.state.isConnected, session.blocks.isEmpty, session.sessions.isEmpty, !scope.isSearching {
            HostEmptyRow { commands.createTerminal(on: session) }
        }
    }
}
