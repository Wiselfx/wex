import SwiftUI
import WexProtocol

/// A server's terminals: one section per session, folding, with a row per window (its
/// focused pane's program, activity, directory), then the terminals in no window. Windows
/// waiting for the user come first when sorted by activity.
///
/// With the activity filter on, the sections give way to the activity view: one row per
/// terminal with something to report, grouped by state (waiting, failed, working, done) or
/// by session, newest first.
///
/// Top bar: the server's name and one menu (create, connection). Bottom: a glass row of
/// Settings, search and filter, and the activity filter (``ListBottomBar``).
///
/// With nothing to show, one line says why: no search match, no activity, or (no network
/// path, nothing cached) the offline block.
struct BlockListView: View {
    /// Kept connected by ``ServerHub`` whether or not this list is shown.
    let session: ServerSession
    @State private var openBlock: BlockInfo?
    @State private var actionError = ""
    @State private var isShowingError = false
    @State private var isShowingConnectionInfo = false
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @Environment(\.openWindow) private var openWindow
    private let ledger = ActivityLedger.shared
    @State private var renaming: BlockInfo?
    @State private var newName = ""
    @State private var isRenaming = false
    @State private var renamingSession: SessionView?
    @State private var newSessionLabel = ""
    @State private var isRenamingSession = false
    @State private var closingSession: SessionView?
    @State private var renamingWindow: (session: SessionView, window: WindowView)?
    @State private var newWindowLabel = ""
    @State private var isRenamingWindow = false
    @AppStorage("blocks.sortByActivity") private var sortByActivity = true
    /// The activity view in place of the sessions.
    @AppStorage("blocks.onlyActivity") private var onlyActivity = false
    @AppStorage("blocks.activityGrouping") private var grouping = ActivityGrouping.priority
    /// Idle terminals get a group of their own in the activity view.
    @AppStorage("blocks.showsIdleInActivity") private var showsIdle = false
    @State private var collapsed: Set<SessionID> = []
    /// Folded groups of the activity view grouped by priority.
    @State private var collapsedStates: Set<Activity.State> = []
    @Namespace private var activitySpace
    /// Which row has its swipe tray open.
    @State private var trays = SwipeTrayController()
    @State private var query = ""
    @State private var isSearching = false
    /// A command from the terminal's palette, held while a terminal is open.
    @State private var pendingCommand: ListCommand?
    @State private var isShowingSettings = false
    private let host: SavedHost

    init(host: SavedHost, session: ServerSession) {
        self.host = host
        self.session = session
    }

    var body: some View {
        List {
            switch session.state {
            case .connecting:
                // A quiet retry after a drop keeps the lists as they are.
                if session.sessions.isEmpty, session.blocks.isEmpty {
                    ProgressView("Connecting")
                }
            case let .reconnecting(attempt, reason):
                if !showsOfflineBlock {
                    Section {
                        Label(reason, systemImage: session.isOnline ? "exclamationmark.triangle" : "wifi.slash")
                            .foregroundStyle(.red)
                        LabeledContent {
                            ProgressView()
                        } label: {
                            Text("Reconnecting")
                            Text("Attempt \(attempt)")
                        }
                        Button("Retry Now") { session.reconnectNow() }
                    }
                }
            case let .halted(reason):
                Section {
                    Label(reason, systemImage: "exclamationmark.octagon")
                        .foregroundStyle(.red)
                    Button("Try Again") { session.reconnectNow() }
                }
            case .connected:
                if let restartedAt = session.restartedAt {
                    Section {
                        Label {
                            Text("The server restarted at \(restartedAt, format: .dateTime.hour().minute()). Terminals are back with their history; programs that were running ended.")
                        } icon: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        Button("Dismiss") { session.restartedAt = nil }
                    }
                }
            }
            if onlyActivity {
                activitySections
            } else {
                sessionSections
            }
        }
        .animation(Motion.fading(Motion.list), value: session.blocks.map(\.id))
        .animation(Motion.fading(Motion.list), value: session.sessions)
        // Not keyed on `onlyActivity`: these values would change with the eye and replace its swap spring.
        .animation(Motion.fading(Motion.list), value: activityBlocks.map(\.id))
        .animation(Motion.fading(Motion.list), value: activityBlocks.map(\.activity.effectiveState))
        .overlay {
            if showsOfflineBlock {
                // After a moment, so a short drop does not flash it.
                DelayedAppearance(delay: .milliseconds(300)) {
                    OfflineBlock(viaTailnet: host.viaTailnet)
                }
            } else if let emptyReason {
                ListMessage(emptyReason.text)
            } else if isConnected, session.blocks.isEmpty {
                ContentUnavailableView {
                    Label("No Terminals", systemImage: "apple.terminal")
                } actions: {
                    Button("New Terminal") { Task { await create() } }
                }
            }
        }
        .animation(Motion.fading(Motion.fade), value: emptyReason)
        .animation(Motion.fading(Motion.fade), value: showsOfflineBlock)
        .onScrollPhaseChange { _, phase in
            if phase.isScrolling { trays.close() }
        }
        .overlay(alignment: .top) {
            // The terminal over this list has its own notice; two would announce twice.
            if openBlock == nil {
                UndoCloseBanner(server: session, edge: .top, failed: show)
            }
        }
        .safeAreaBar(edge: .bottom) {
            BlockListBottomBar(
                query: $query, isSearching: $isSearching, sortsByActivity: $sortByActivity,
                onlyActivity: $onlyActivity, grouping: $grouping, showsIdle: $showsIdle,
                attentionCount: attentionCount, openSettings: { isShowingSettings = true },
                markAllRead: session.markAllSeen
            )
        }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbarBackgroundVisibility(.hidden, for: .bottomBar)
        .navigationTitle(host.name)
        .navigationDestination(item: $openBlock) { block in
            TerminalScreen(server: session, block: block)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                serverMenu
            }
        }
        .sheet(isPresented: $isShowingSettings) { SettingsView() }
        .alert("Rename Terminal", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Rename") { Task { await rename() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("An empty name shows the program's title.")
        }
        .confirmationDialog(
            "Close \(closingSession?.label ?? "")?", isPresented: isClosingSession, titleVisibility: .visible,
            presenting: closingSession
        ) { item in
            Button("Close Session", role: .destructive) { Task { await destroy(item) } }
        } message: { item in
            closeMessage(item)
        }
        .alert("Rename Session", isPresented: $isRenamingSession) {
            TextField("Label", text: $newSessionLabel)
            Button("Rename") { Task { await renameSession() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("An empty label restores the default.")
        }
        .alert("Rename Window", isPresented: $isRenamingWindow) {
            TextField("Label", text: $newWindowLabel)
            Button("Rename") { Task { await renameWindow() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("An empty label restores the default.")
        }
        .alert("Request Failed", isPresented: $isShowingError) {
        } message: {
            Text(actionError)
        }
        .onChange(of: IntentRouter.shared.pending, initial: true) { openRequestedTerminal() }
        .onChange(of: isConnected) { openRequestedTerminal() }
        .onChange(of: session.listRequest) { _, request in
            pendingCommand = request?.command
            runPendingCommand()
        }
        .onChange(of: openBlock) { runPendingCommand() }
        .onChange(of: session.focusRequest) { _, request in
            // With a terminal open, its screen switches blocks itself.
            guard openBlock == nil, let request, let block = session.blocks.first(where: { $0.id == request.block }) else { return }
            openBlock = block
        }
        .task {
            await ActivityNotifier.shared.requestAuthorization()
        }
        .sheet(isPresented: $isShowingConnectionInfo) {
            ConnectionInfoView(session: session)
        }
    }

    /// One section per session with a row per window, then the terminals in no window.
    @ViewBuilder private var sessionSections: some View {
        ForEach(session.sessions) { item in
            let windows = shownWindows(item)
            if !windows.isEmpty || !isFiltering {
                Section(isExpanded: expanded(item)) {
                    ForEach(Array(windows.enumerated()), id: \.element.id) { index, window in
                        windowRow(window, in: item, index: index, count: windows.count)
                    }
                } header: {
                    sessionHeader(item)
                }
            }
        }
        let detached = sorted(session.detachedBlocks).filter(isShown)
        if !detached.isEmpty {
            Section {
                rows(detached)
            } header: {
                if !session.sessions.isEmpty {
                    Text("Terminals")
                }
            }
        }
    }

    /// The activity view: a section per state, or per session.
    @ViewBuilder private var activitySections: some View {
        switch grouping {
        case .priority:
            ForEach(ActivityGroup.groups(of: searched, showsIdle: showsIdle)) { group in
                let open = isOpen(group.state)
                Section {
                    if open {
                        rows(group.blocks, activityRows: true)
                    }
                } header: {
                    ActivityGroupHeader(title: group.state.groupTitle, isOpen: open) { toggle(group.state) }
                }
            }
        case .session:
            ForEach(session.sessions) { item in
                let blocks = activityBlocks.filter { item.window(of: $0.id) != nil }
                if !blocks.isEmpty {
                    Section(isExpanded: expanded(item)) {
                        rows(blocks, activityRows: true)
                    } header: {
                        sessionHeader(item)
                    }
                }
            }
            let detached = activityBlocks.filter { session.place(of: $0.id) == nil }
            if !detached.isEmpty {
                Section {
                    rows(detached, activityRows: true)
                } header: {
                    if !session.sessions.isEmpty {
                        Text("Terminals")
                    }
                }
            }
        }
    }

    /// The blocks that pass the search.
    private var searched: [BlockInfo] {
        session.blocks.filter(isShown)
    }

    /// What the activity view lists, in order: idle blocks only if asked for, the most urgent
    /// state first, newest first within it.
    private var activityBlocks: [BlockInfo] {
        ActivityGroup.listed(searched, showsIdle: showsIdle)
    }

    private func isOpen(_ state: Activity.State) -> Bool {
        !collapsedStates.contains(state) || isFiltering
    }

    private func toggle(_ state: Activity.State) {
        withAnimation(Motion.moving(Motion.fold)) {
            collapsedStates.formSymmetricDifference([state])
        }
    }

    /// Why the list shows no rows while it is searched or filtered.
    private var emptyReason: FilteredEmptyReason? {
        // The first connect shows its own spinner; nothing is known yet to call the list empty.
        if case .connecting = session.state, session.blocks.isEmpty { return nil }
        if showsOfflineBlock { return nil }
        let hasRows = if onlyActivity {
            !activityBlocks.isEmpty
        } else {
            session.sessions.contains { !shownWindows($0).isEmpty } || !session.detachedBlocks.filter(isShown).isEmpty
        }
        return FilteredEmptyReason(hasRows: hasRows, isSearching: isFiltering, isOnlyActivity: onlyActivity)
    }

    /// No network path and nothing cached: the list has nothing to show but that.
    private var showsOfflineBlock: Bool {
        guard case .reconnecting = session.state, !session.isOnline else { return false }
        return session.sessions.isEmpty && session.blocks.isEmpty
    }

    /// The confirmation text for closing a session: how many terminals end, what state they
    /// are in, and which programs are running.
    private func closeMessage(_ item: SessionView) -> Text {
        let ids = Set(item.windows.flatMap(\.layout.blocks))
        let affected = session.blocks.filter { ids.contains($0.id) }
        let tally = ActivityTally(blocks: affected, unread: Set(affected.filter { ledger.needsAttention($0) }.map(\.id)))
        let running = affected.filter { [.working, .blocked].contains($0.activity.effectiveState) }.map(\.displayName)
        guard let counts = tally.phrase else {
            return Text("Its \(ids.count) terminals end. This cannot be undone.")
        }
        if running.isEmpty {
            return Text("Its \(ids.count) terminals end, among them \(counts). This cannot be undone.")
        }
        return Text("Its \(ids.count) terminals end, among them \(counts). Running now: \(running.formatted(.list(type: .and))). This cannot be undone.")
    }

    /// Rows for `blocks`: the normal row, or the activity row.
    private func rows(_ blocks: [BlockInfo], activityRows: Bool = false) -> some View {
        ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
            SwipeActionRow(id: block.id, trays: trays) {
                startRename(block)
            } close: {
                Task { await close(block) }
            } content: {
                blockButton(block, activityRows: activityRows)
            }
            .modifier(RowExitStagger(index: index, count: blocks.count))
        }
    }

    /// A terminal's row: opens it; its context menu holds the row's other commands.
    private func blockButton(_ block: BlockInfo, activityRows: Bool) -> some View {
        Button {
            openBlock = block
        } label: {
            if activityRows {
                ActivityRow(
                    block: block, sessionLabel: grouping == .priority ? session.place(of: block.id)?.session.label : nil,
                    needsAttention: ledger.needsAttention(block), isMuted: ledger.isMuted(block),
                    isOpen: session.shownBlock == block.id
                )
            } else {
                BlockRow(block: block, forwarded: Set(session.forwardedPorts.keys), needsAttention: ledger.needsAttention(block), isMuted: ledger.isMuted(block))
            }
        }
        .foregroundStyle(.primary)
        .modifier(ActivityRowGlide(block: block.id, namespace: activitySpace, isActive: activityRows))
        .contextMenu {
            if supportsMultipleWindows {
                Button("Open in New Window", systemImage: "macwindow.badge.plus") {
                    openWindow(id: TerminalWindow.sceneID, value: TerminalWindowTarget(host: host.id, block: block.id.rawValue))
                }
            }
            Button("Rename", systemImage: "pencil") { startRename(block) }
            if ledger.isMuted(block) {
                Button("Unmute", systemImage: "bell") { session.setMuted(block.id, false) }
            } else {
                if ledger.needsAttention(block) {
                    Button("Mark as Read", systemImage: "circle") { session.markSeen(block.id) }
                } else {
                    Button("Mark as Unread", systemImage: "circle.fill") { session.markUnread(block.id) }
                }
                Button("Mute", systemImage: "bell.slash") { session.setMuted(block.id, true) }
            }
            if session.place(of: block.id) != nil {
                Button("Detach from Window", systemImage: "rectangle.portrait.and.arrow.right") {
                    Task { await detach(block) }
                }
            }
            Button("Close", systemImage: "xmark", role: .destructive) { Task { await close(block) } }
        }
    }

    /// The session's name and activity, New Window, and a chevron that folds it; its menu
    /// renames or closes it.
    private func sessionHeader(_ item: SessionView) -> some View {
        let isCollapsed = collapsed.contains(item.id)
        return HStack(spacing: 8) {
            Menu {
                Button("New Window", systemImage: "plus") { Task { await newWindow(in: item) } }
                Button("Rename Session…", systemImage: "pencil") {
                    renamingSession = item
                    newSessionLabel = item.label
                    isRenamingSession = true
                }
                Button("Close Session…", systemImage: "xmark", role: .destructive) { closingSession = item }
            } label: {
                HStack(spacing: 6) {
                    Text(item.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if isCollapsed {
                        ActivityDot(state: listedState(item.windows.flatMap(\.layout.blocks)))
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            Button("New Window", systemImage: "plus.circle") { Task { await newWindow(in: item) } }
                .labelStyle(.iconOnly)
                .disabled(!isConnected)
            Button(isCollapsed ? "Expand" : "Collapse", systemImage: "chevron.down") {
                withAnimation(Motion.moving(Motion.fold)) {
                    collapsed.formSymmetricDifference([item.id])
                }
            }
            .labelStyle(.iconOnly)
            .rotationEffect(.degrees(isCollapsed ? -90 : 0))
        }
        .font(.body)
        .foregroundStyle(.secondary)
        .textCase(nil)
        .buttonStyle(.borderless)
    }

    private func expanded(_ item: SessionView) -> Binding<Bool> {
        Binding { isFiltering || !collapsed.contains(item.id) } set: { open in
            if open { collapsed.remove(item.id) } else { collapsed.insert(item.id) }
        }
    }

    /// One window: its focused pane's row, with the pane count; opens on that pane. `index` of
    /// `count` is its place among its session's rows.
    @ViewBuilder private func windowRow(_ window: WindowView, in item: SessionView, index: Int, count: Int) -> some View {
        if let block = session.blocks.first(where: { $0.id == window.focusedBlock }) {
            SwipeActionRow(id: window.id, trays: trays) {
                startRename(window, in: item)
            } close: {
                Task { await closeWindow(window, in: item) }
            } content: {
                windowButton(window, block: block, in: item)
            }
            .modifier(RowExitStagger(index: index, count: count))
        }
    }

    /// A window's row button, its context menu holding the row's other commands.
    private func windowButton(_ window: WindowView, block: BlockInfo, in item: SessionView) -> some View {
        Button {
            openBlock = block
        } label: {
            BlockRow(
                block: block, forwarded: Set(session.forwardedPorts.keys),
                needsAttention: window.layout.blocks.contains { id in session.blocks.first { $0.id == id }.map { ledger.needsAttention($0) } ?? false },
                isMuted: ledger.isMuted(block), panes: window.layout.blocks.count
            )
        }
        .foregroundStyle(.primary)
        .contextMenu {
            if supportsMultipleWindows {
                Button("Open in New Window", systemImage: "macwindow.badge.plus") {
                    openWindow(id: TerminalWindow.sceneID, value: TerminalWindowTarget(host: host.id, block: block.id.rawValue))
                }
            }
            Button("Rename Window…", systemImage: "pencil") { startRename(window, in: item) }
            readAndMute(block)
            Button("Close Window", systemImage: "xmark", role: .destructive) { Task { await closeWindow(window, in: item) } }
        }
    }

    @ViewBuilder private func readAndMute(_ block: BlockInfo) -> some View {
        if ledger.isMuted(block) {
            Button("Unmute", systemImage: "bell") { session.setMuted(block.id, false) }
        } else {
            if ledger.needsAttention(block) {
                Button("Mark as Read", systemImage: "circle") { session.markSeen(block.id) }
            } else {
                Button("Mark as Unread", systemImage: "circle.fill") { session.markUnread(block.id) }
            }
            Button("Mute", systemImage: "bell.slash") { session.setMuted(block.id, true) }
        }
    }

    /// Create and connection; Mark All as Read.
    private var serverMenu: some View {
        Menu {
            Section {
                if session.supportsSessions {
                    Button("New Session", systemImage: "rectangle.stack.badge.plus") { Task { await createSession() } }
                }
                Button("New Terminal", systemImage: "apple.terminal") { Task { await create() } }
            }
            .disabled(!isConnected)
            Section {
                Button("Mark All as Read", systemImage: "checkmark.circle") { session.markAllSeen() }
                    .disabled(attentionCount == 0)
            }
            Section {
                Button("Connection Info", systemImage: "antenna.radiowaves.left.and.right") { isShowingConnectionInfo = true }
                Button("Reconnect", systemImage: "arrow.clockwise") { session.reconnectNow() }
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        .menuOrder(.fixed)
    }

    /// The search text without surrounding white space; empty means no search.
    private var needle: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isFiltering: Bool { !needle.isEmpty }

    /// The session's windows that pass the search, sorted.
    private func shownWindows(_ item: SessionView) -> [WindowView] {
        let windows = item.windows.filter { window in
            window.layout.blocks.contains { id in session.blocks.first { $0.id == id }.map { isShown($0) } ?? false }
                || isFiltering && window.label.localizedStandardContains(needle)
        }
        guard sortByActivity else { return windows }
        return windows.enumerated().sorted { a, b in
            let (ra, rb) = (rank(a.element), rank(b.element))
            return ra != rb ? ra > rb : a.offset < b.offset
        }.map(\.element)
    }

    private func rank(_ window: WindowView) -> Int {
        window.layout.blocks.compactMap { id in session.blocks.first { $0.id == id } }.map(Self.rank).max() ?? 0
    }

    /// Passes the search (name, program, directory).
    private func isShown(_ block: BlockInfo) -> Bool {
        guard isFiltering else { return true }
        return [block.displayName, block.process, block.pwd].contains { $0.localizedStandardContains(needle) }
    }

    /// Creation or layout order, or by what needs the user first: waiting, failed, working,
    /// done, then the rest.
    private func sorted(_ blocks: [BlockInfo]) -> [BlockInfo] {
        guard sortByActivity else { return blocks }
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

    private var attentionCount: Int {
        session.blocks.count { ledger.needsAttention($0) }
    }

    /// The most urgent status among `ids` whose kind shows in lists.
    private func listedState(_ ids: [BlockID]) -> Activity.State? {
        session.blocks
            .filter { ids.contains($0.id) && ($0.activity.state.flatMap { AlertKind($0) }?.showsInList ?? false) }
            .mostUrgentState
    }

    private var isClosingSession: Binding<Bool> {
        Binding { closingSession != nil } set: { if !$0 { closingSession = nil } }
    }

    /// Runs the palette's command once no terminal covers the list.
    private func runPendingCommand() {
        guard openBlock == nil, let command = pendingCommand else { return }
        pendingCommand = nil
        switch command {
        case .toggleActivity:
            withAnimation(Motion.moving(Motion.swap)) { onlyActivity.toggle() }
        case .focusSearch:
            withAnimation(Motion.morphing(Motion.chrome)) { isSearching = true }
        }
    }

    private func startRename(_ window: WindowView, in item: SessionView) {
        renamingWindow = (item, window)
        newWindowLabel = window.label
        isRenamingWindow = true
    }

    private func startRename(_ block: BlockInfo) {
        newName = block.name
        renaming = block
        isRenaming = true
    }

    private var isConnected: Bool {
        if case .connected = session.state { true } else { false }
    }

    private func create() async {
        do {
            openBlock = try await session.createBlock()
        } catch {
            show(error)
        }
    }

    private func createSession() async {
        do {
            openBlock = try await session.createSession()
        } catch {
            show(error)
        }
    }

    private func newWindow(in item: SessionView) async {
        do {
            openBlock = try await session.newWindow(in: item.id)
        } catch {
            show(error)
        }
    }

    private func renameSession() async {
        guard let item = renamingSession else { return }
        renamingSession = nil
        do {
            try await session.renameSession(item.id, to: newSessionLabel.trimmingCharacters(in: .whitespaces))
        } catch {
            show(error)
        }
    }

    private func renameWindow() async {
        guard let target = renamingWindow else { return }
        renamingWindow = nil
        do {
            try await session.renameWindow(target.window.id, in: target.session.id, to: newWindowLabel.trimmingCharacters(in: .whitespaces))
        } catch {
            show(error)
        }
    }

    private func closeWindow(_ window: WindowView, in item: SessionView) async {
        do {
            try await session.closeWindow(window.id, in: item.id)
        } catch {
            show(error)
        }
    }

    private func destroy(_ item: SessionView) async {
        do {
            try await session.destroySession(item.id)
        } catch {
            show(error)
        }
    }

    private func detach(_ block: BlockInfo) async {
        do {
            try await session.detach(block.id)
        } catch {
            show(error)
        }
    }

    /// Opens the terminal a shortcut asked for on this server, once connected.
    private func openRequestedTerminal() {
        guard isConnected, let request = IntentRouter.shared.take(for: host.id) else { return }
        if let block = request.block {
            session.requestFocus(block)
            return
        }
        Task {
            do {
                let block = try await session.createBlock(cwd: request.folder)
                openBlock = block
                if let command = request.command {
                    try await session.type(command + "\r", into: block.id)
                }
            } catch {
                show(error)
            }
        }
    }

    private func rename() async {
        guard let block = renaming else { return }
        renaming = nil
        do {
            try await session.renameBlock(block.id, to: newName.trimmingCharacters(in: .whitespaces))
        } catch {
            show(error)
        }
    }

    private func close(_ block: BlockInfo) async {
        do {
            try await session.closeBlock(block.id)
        } catch {
            show(error)
        }
    }

    private func show(_ error: any Error) {
        actionError = error.localizedDescription
        isShowingError = true
    }
}
