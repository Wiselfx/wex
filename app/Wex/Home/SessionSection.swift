import SwiftUI
import WexProtocol

/// One session in the home list: its heading, and under it, unless folded, `content`: a card.
/// Folding turns the heading's chevron and moves the rows below. A search opens every session.
struct SessionSection<Content: View>: View {
    let item: SessionView
    let session: ServerSession
    let isFirst: Bool
    let isSearching: Bool
    @ViewBuilder let content: Content

    @Environment(HomeFolds.self) private var folds
    @Environment(HomeCommands.self) private var commands
    private let ledger = ActivityLedger.shared

    var body: some View {
        let isFolded = folds.isFolded(key) && !isSearching
        VStack(spacing: 0) {
            SessionHeading(
                item: item, isFirst: isFirst, isFolded: isFolded, isConnected: session.state.isConnected,
                state: listedState, toggle: toggle,
                newTab: { commands.newWindow(in: item, on: session) },
                rename: { commands.beginRename(item, on: session) },
                close: { commands.confirmClose(item, on: session) }
            )
            if !isFolded {
                content
            }
        }
    }

    private var key: FoldKey {
        .session(SessionKey(host: session.host.id, session: item.id))
    }

    private func toggle() {
        withAnimation(Motion.moving(Motion.fold)) { folds.toggle(key) }
    }

    /// The most urgent status among the session's tabs whose kind shows in lists.
    private var listedState: Activity.State? {
        let ids = Set(item.windows.flatMap(\.layout.blocks))
        return session.blocks
            .filter { ids.contains($0.id) && ($0.activity.state.flatMap { AlertKind($0) }?.showsInList ?? false) }
            .mostUrgentState
    }
}
