import Foundation
import WexProtocol

/// What one server's part of the home list shows under a ``ListScope``: its sessions' windows
/// that pass the search, sorted; the terminals in no window; the activity view's blocks.
/// Windows waiting for the user come first when sorted by activity.
@MainActor
struct SessionListing {
    let session: ServerSession
    let scope: ListScope
    private let blocksByID: [BlockID: BlockInfo]

    init(session: ServerSession, scope: ListScope) {
        self.session = session
        self.scope = scope
        blocksByID = Dictionary(session.blocks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Whether the list shows anything of this server in the current view.
    var hasRows: Bool {
        if scope.onlyActivity {
            !activityBlocks.isEmpty
        } else {
            session.sessions.contains { !windows(of: $0).isEmpty } || !detached.isEmpty
        }
    }

    /// The rows of `item`'s card: windows that pass the search, sorted, each with its block.
    /// A window whose block has not arrived has no row.
    func entries(of item: SessionView) -> [TabEntry] {
        windows(of: item).compactMap { window in
            blocksByID[window.focusedBlock].map { TabEntry(block: $0, window: window, panes: window.layout.blocks.count) }
        }
    }

    /// The windows of `item` that pass the search, sorted. A window none of whose blocks have
    /// arrived is left out.
    func windows(of item: SessionView) -> [WindowView] {
        let windows = item.windows.filter { window in
            window.layout.blocks.contains { id in blocksByID[id].map(isShown) ?? false }
                || scope.isSearching && window.label.localizedStandardContains(scope.needle)
        }
        guard scope.sortsByActivity else { return windows }
        return windows.enumerated().sorted { a, b in
            let (ra, rb) = (rank(a.element), rank(b.element))
            return ra != rb ? ra > rb : a.offset < b.offset
        }.map(\.element)
    }

    /// The terminals in no window that pass the search, sorted.
    var detached: [BlockInfo] {
        sorted(session.detachedBlocks).filter(isShown)
    }

    /// The blocks that pass the search.
    var searched: [BlockInfo] {
        session.blocks.filter(isShown)
    }

    /// What the activity view lists, in order: idle blocks only if asked for, the most urgent
    /// state first, newest first within it.
    var activityBlocks: [BlockInfo] {
        ActivityGroup.listed(searched, showsIdle: scope.showsIdle)
    }

    /// Passes the search (name, program, directory).
    func isShown(_ block: BlockInfo) -> Bool {
        guard scope.isSearching else { return true }
        return [block.displayName, block.process, block.pwd].contains { $0.localizedStandardContains(scope.needle) }
    }

    private func rank(_ window: WindowView) -> Int {
        window.layout.blocks.compactMap { blocksByID[$0] }.map(Self.rank).max() ?? 0
    }

    /// Creation or layout order, or by what needs the user first: waiting, failed, working,
    /// done, then the rest.
    private func sorted(_ blocks: [BlockInfo]) -> [BlockInfo] {
        guard scope.sortsByActivity else { return blocks }
        return blocks.enumerated().sorted { a, b in
            let (ra, rb) = (Self.rank(a.element), Self.rank(b.element))
            if ra != rb { return ra > rb }
            // Newest report first within a status; ties keep their place.
            let (sa, sb) = (a.element.activity.since ?? 0, b.element.activity.since ?? 0)
            return sa != sb ? sa > sb : a.offset < b.offset
        }.map(\.element)
    }

    private static func rank(_ block: BlockInfo) -> Int {
        switch block.activity.state {
        case .blocked: 5
        case .error: 4
        case .working: 3
        case .done: 2
        case .idle, nil: block.state == .exited ? 0 : 1
        }
    }
}
