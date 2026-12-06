import Ghostty
import SwiftUI
import WexProtocol

/// One server's part of the activity view: a card per state (waiting, failed, working, done),
/// or per session, newest report first.
struct HostActivity: View {
    let host: UUID
    let session: ServerSession
    let listing: SessionListing
    let trays: SwipeTrayController
    let space: Namespace.ID

    @Environment(HomeFolds.self) private var folds

    var body: some View {
        let scope = listing.scope
        VStack(spacing: 0) {
            switch scope.grouping {
            case .priority:
                ForEach(Array(ActivityGroup.groups(of: listing.searched, showsIdle: scope.showsIdle).enumerated()), id: \.element.id) { index, group in
                    let key = FoldKey.group(host: host, state: group.state)
                    let isOpen = !folds.isFolded(key) || scope.isSearching
                    VStack(spacing: 0) {
                        ActivityGroupHeader(title: group.state.groupTitle, isOpen: isOpen) { toggle(key) }
                            .padding(.leading, HomeListMetrics.sideMargin)
                            .frame(minHeight: HomeListMetrics.hitSize)
                            .padding(.horizontal, HomeListMetrics.sideMargin)
                            .padding(.top, HomeListMetrics.headingTop(isFirst: index == 0))
                            .padding(.bottom, HomeListMetrics.headingBottom)
                        if isOpen {
                            ActivityCard(blocks: group.blocks, session: session, showsSession: true, trays: trays, space: space)
                        }
                    }
                }
            case .session:
                let sessions = session.sessions.filter { item in
                    listing.activityBlocks.contains { item.window(of: $0.id) != nil }
                }
                ForEach(Array(sessions.enumerated()), id: \.element.id) { index, item in
                    SessionSection(item: item, session: session, isFirst: index == 0, isSearching: scope.isSearching) {
                        ActivityCard(
                            blocks: listing.activityBlocks.filter { item.window(of: $0.id) != nil },
                            session: session, showsSession: false, trays: trays, space: space
                        )
                    }
                }
                let detached = listing.activityBlocks.filter { session.place(of: $0.id) == nil }
                if !detached.isEmpty {
                    DetachedSection(showsTitle: !session.sessions.isEmpty) {
                        ActivityCard(blocks: detached, session: session, showsSession: false, trays: trays, space: space)
                    }
                }
            }
        }
        // Not keyed on the view: these values would change with the eye and replace its swap spring.
        .animation(Motion.fading(Motion.list), value: listing.activityBlocks.map(\.id))
        .animation(Motion.fading(Motion.list), value: listing.activityBlocks.map(\.activity.effectiveState))
    }

    private func toggle(_ key: FoldKey) {
        withAnimation(Motion.moving(Motion.fold)) { folds.toggle(key) }
    }
}
