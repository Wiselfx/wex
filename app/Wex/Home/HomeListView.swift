import SwiftUI
import WexClient

/// Every saved server on one scrolling surface: per server a header, then per session a heading
/// and a card of tab rows. A tap on a row pushes its terminal. Folding a host or a session
/// moves the rows below it; searching opens everything. No navigation bar: the glass row at the
/// foot holds Settings, search and filter, and the activity eye (``HomeBottomBar``).
///
/// With the activity filter on, the sessions give way to the activity view: per server the
/// terminals with something to report, grouped by state (waiting, failed, working, done) or
/// by session, newest first. With nothing to show, one line says why: no search match, no
/// activity, no server switched on, or (no network path, nothing cached) the offline block.
/// With no server saved, ``FirstRunView`` covers the list.
struct HomeListView: View {
    @Environment(HostStore.self) private var store
    @Environment(ServerHub.self) private var hub
    @State private var commands = HomeCommands()
    @State private var folds = HomeFolds()
    /// Which row has its swipe tray open.
    @State private var trays = SwipeTrayController()
    @State private var isAdding = false
    @State private var isShowingTailnet = false
    @State private var isShowingSettings = false
    @State private var isScanningFirst = false
    @State private var query = ""
    @State private var isSearching = false
    @Namespace private var activitySpace
    @AppStorage("hosts.filter") private var hostFilter = HostFilter()
    @AppStorage("blocks.sortByActivity") private var sortByActivity = true
    @AppStorage("blocks.onlyActivity") private var onlyActivity = false
    @AppStorage("blocks.activityGrouping") private var grouping = ActivityGrouping.priority
    @AppStorage("blocks.showsIdleInActivity") private var showsIdle = false
    /// A `wex://add` link to confirm.
    @Binding var incoming: HostLink?
    private let ledger = ActivityLedger.shared

    var body: some View {
        let shown = shownHosts()
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(shown) { entry in
                        HostSection(
                            host: entry.host, session: entry.session, scope: entry.scope,
                            trays: trays, space: activitySpace
                        )
                    }
                }
                .padding(.top, 8)
                .animation(Motion.moving(Motion.list), value: shown.map(\.id))
            }
            .background { Color(.systemGroupedBackground).ignoresSafeArea() }
            .environment(commands)
            .environment(folds)
            .overlay { emptyState(shown) }
            .animation(Motion.fading(Motion.fade), value: hostReason(shown))
            .animation(Motion.fading(Motion.fade), value: activityReason(shown))
            .animation(Motion.fading(Motion.fade), value: showsOfflineBlock(shown))
            .onScrollPhaseChange { _, phase in
                if phase.isScrolling { trays.close() }
            }
            .overlay(alignment: .top) {
                // The terminal over this list has its own notice; two would announce twice.
                if commands.openTerminal == nil {
                    ZStack(alignment: .top) {
                        ForEach(shown) { entry in
                            if let session = entry.session {
                                UndoCloseBanner(server: session, edge: .top, failed: commands.show)
                            }
                        }
                    }
                }
            }
            .background { requestRelays }
            .safeAreaBar(edge: .bottom) {
                HomeBottomBar(
                    query: $query, isSearching: $isSearching, sortsByActivity: $sortByActivity,
                    onlyActivity: $onlyActivity, grouping: $grouping, showsIdle: $showsIdle,
                    hostFilter: $hostFilter, hosts: store.hosts, attentionCount: attentionCount(shown),
                    openSettings: { isShowingSettings = true }, markAllRead: { markAllRead(shown) },
                    addHost: { isAdding = true }
                )
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .toolbarBackgroundVisibility(.hidden, for: .bottomBar)
            .navigationTitle("Wex")
            .navigationDestination(item: $commands.openTerminal) { target in
                if let session = hub.sessions[target.host] {
                    TerminalScreen(server: session, block: target.block)
                }
            }
            .homeAlerts(commands)
            .sheet(isPresented: $isScanningFirst) {
                AddHostView(startsScanning: true)
            }
            .sheet(isPresented: $isAdding) {
                AddHostView()
            }
            .sheet(item: $incoming) { link in
                AddHostView(link: link)
            }
            .sheet(isPresented: $isShowingTailnet) {
                TailnetView()
            }
            .sheet(isPresented: $isShowingSettings) {
                SettingsView()
            }
        }
        .onContinueUserActivity(TerminalActivity.type) { activity in
            IntentRouter.shared.pending = TerminalActivity.request(from: activity, hosts: store.hosts)
        }
    }

    // MARK: Overlay

    @ViewBuilder private func emptyState(_ shown: [ShownHost]) -> some View {
        if store.hosts.isEmpty {
            FirstRunView {
                isScanningFirst = true
            } signIn: {
                isShowingTailnet = true
            } enterAddress: {
                isAdding = true
            }
            .background(Color(.systemGroupedBackground))
        } else if showsOfflineBlock(shown) {
            // After a moment, so a short drop does not flash it.
            DelayedAppearance(delay: .milliseconds(300)) {
                OfflineBlock(viaTailnet: shown.contains { $0.host.viaTailnet })
            }
            // The host headers stay under it; their menus (Reconnect, Edit Host) stay reachable.
            .allowsHitTesting(false)
        } else if let reason = hostReason(shown) {
            ListMessage(reason.text)
        } else if let reason = activityReason(shown) {
            ListMessage(reason.text)
        }
    }

    /// Watches every saved server for requests, shown or not.
    private var requestRelays: some View {
        ForEach(store.hosts) { host in
            if let session = hub.session(for: host) {
                HostRequestRelay(host: host, session: session, commands: commands, run: run)
            }
        }
    }

    // MARK: Scope

    private var needle: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var scope: ListScope {
        ListScope(
            needle: needle, sortsByActivity: sortByActivity, onlyActivity: onlyActivity,
            grouping: grouping, showsIdle: showsIdle
        )
    }

    /// The saved servers that pass the filter and the search, in saved order. A server shows if
    /// the search matches its name or address, or something it holds; in the activity view,
    /// if it holds activity.
    private func shownHosts() -> [ShownHost] {
        let scope = scope
        return store.hosts.compactMap { host in
            let session = hub.session(for: host)
            guard hostFilter.admits(host, isOnline: session?.state.isConnected ?? false) else { return nil }
            let matches = !scope.isSearching
                || host.name.localizedStandardContains(scope.needle)
                || host.url.absoluteString.localizedStandardContains(scope.needle)
            let hostScope = matches ? scope.unsearched : scope
            let hasRows = session.map { SessionListing(session: $0, scope: hostScope).hasRows } ?? false
            guard hasRows || (matches && !scope.onlyActivity) else { return nil }
            return ShownHost(host: host, session: session, scope: hostScope)
        }
    }

    private func hostReason(_ shown: [ShownHost]) -> HostEmptyReason? {
        HostEmptyReason(
            hasRows: !shown.isEmpty, isSearching: !needle.isEmpty,
            isNoneSelected: hostFilter.excludesAll(store.hosts), isOnlineOnly: hostFilter.onlineOnly,
            isAllSelected: hostFilter.includesAll(store.hosts)
        )
    }

    private func activityReason(_ shown: [ShownHost]) -> FilteredEmptyReason? {
        FilteredEmptyReason(hasRows: !shown.isEmpty, isSearching: !needle.isEmpty, isOnlyActivity: onlyActivity)
    }

    /// Every shown server is unreachable with nothing cached.
    private func showsOfflineBlock(_ shown: [ShownHost]) -> Bool {
        !shown.isEmpty && shown.allSatisfy { $0.session?.isOfflineWithNothing ?? false }
    }

    // MARK: Actions

    private func attentionCount(_ shown: [ShownHost]) -> Int {
        shown.compactMap(\.session).reduce(0) { total, session in
            total + session.blocks.count { ledger.needsAttention($0) }
        }
    }

    private func markAllRead(_ shown: [ShownHost]) {
        shown.compactMap(\.session).forEach { $0.markAllSeen() }
    }

    /// Runs a command the terminal's palette handed to the list.
    private func run(_ command: ListCommand) {
        switch command {
        case .toggleActivity:
            withAnimation(Motion.moving(Motion.swap)) { onlyActivity.toggle() }
        case .focusSearch:
            withAnimation(Motion.morphing(Motion.chrome)) { isSearching = true }
        }
    }
}
