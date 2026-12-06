import SwiftUI
import WexProtocol

/// A server's terminals: one section per session, folding, with a row per window (its
/// focused pane's program, activity, directory), then the terminals in no window. Windows
/// waiting for the user come first when sorted by activity.
///
/// Top bar: the server's name and one menu (create, activity, connection, sorting). Bottom
/// bar: Settings, search, and the activity filter.
struct BlockListView: View {
    /// Kept connected by ``ServerHub`` whether or not this list is shown.
    let session: ServerSession
    @State private var openBlock: BlockInfo?
    @State private var actionError = ""
    @State private var isShowingError = false
    @State private var isShowingActivity = false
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
    /// Only windows and terminals with something to report.
    @AppStorage("blocks.onlyActivity") private var onlyActivity = false
    @State private var collapsed: Set<SessionID> = []
    @State private var query = ""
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
            ForEach(session.sessions) { item in
                let windows = shownWindows(item)
                if !windows.isEmpty || !isFiltering {
                    Section(isExpanded: expanded(item)) {
                        ForEach(windows) { window in
                            windowRow(window, in: item)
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
        .animation(Motion.fading(.default), value: session.blocks.map(\.id))
        .animation(Motion.fading(.default), value: session.sessions)
        .overlay {
            if isConnected, session.blocks.isEmpty {
                ContentUnavailableView {
                    Label("No Terminals", systemImage: "apple.terminal")
                } actions: {
                    Button("New Terminal") { Task { await create() } }
                }
            }
        }
        .overlay(alignment: .bottom) {
            UndoCloseBanner(server: session, failed: show)
        }
        .animation(Motion.fading(.snappy), value: session.lastClosed)
        .navigationTitle(host.name)
        .navigationDestination(item: $openBlock) { block in
            TerminalScreen(server: session, block: block)
        }
        .searchable(text: $query, prompt: "Search Terminals")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                serverMenu
            }
            ToolbarItem(placement: .bottomBar) {
                Button("Settings", systemImage: "gear") { isShowingSettings = true }
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            DefaultToolbarItem(kind: .search, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                activityFilter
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
            let ids = item.windows.flatMap(\.layout.blocks)
            let busy = session.blocks.filter { ids.contains($0.id) && ($0.activity.state == .working || $0.activity.state == .blocked) }
            if busy.isEmpty {
                Text("Its \(ids.count) terminals end. This cannot be undone.")
            } else {
                Text("Its \(ids.count) terminals end, \(busy.count) of them with a program working or waiting: \(busy.map(\.displayName).joined(separator: ", ")). This cannot be undone.")
            }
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
        .sheet(isPresented: $isShowingActivity) {
            ActivityListView(blocks: session.blocks) { block in
                session.requestFocus(block.id)
            }
        }
    }

    private func rows(_ blocks: [BlockInfo]) -> some View {
        ForEach(blocks) { block in
            Button {
                openBlock = block
            } label: {
                BlockRow(block: block, forwarded: Set(session.forwardedPorts.keys), needsAttention: ledger.needsAttention(block), isMuted: ledger.isMuted(block))
            }
            .foregroundStyle(.primary)
            .swipeActions {
                Button("Close", systemImage: "xmark", role: .destructive) { Task { await close(block) } }
                Button("Rename", systemImage: "pencil") { startRename(block) }
                    .tint(.indigo)
            }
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
                withAnimation(Motion.moving(.spring(response: 0.3, dampingFraction: 0.9))) {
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

    /// One window: its focused pane's row, with the pane count; opens on that pane.
    private func windowRow(_ window: WindowView, in item: SessionView) -> some View {
        let block = session.blocks.first { $0.id == window.focusedBlock }
        return Group {
            if let block {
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
                .swipeActions {
                    Button("Close", systemImage: "xmark", role: .destructive) { Task { await closeWindow(window, in: item) } }
                    Button("Rename", systemImage: "pencil") {
                        renamingWindow = (item, window)
                        newWindowLabel = window.label
                        isRenamingWindow = true
                    }
                    .tint(.indigo)
                }
                .contextMenu {
                    if supportsMultipleWindows {
                        Button("Open in New Window", systemImage: "macwindow.badge.plus") {
                            openWindow(id: TerminalWindow.sceneID, value: TerminalWindowTarget(host: host.id, block: block.id.rawValue))
                        }
                    }
                    Button("Rename Window…", systemImage: "pencil") {
                        renamingWindow = (item, window)
                        newWindowLabel = window.label
                        isRenamingWindow = true
                    }
                    readAndMute(block)
                    Button("Close Window", systemImage: "xmark", role: .destructive) { Task { await closeWindow(window, in: item) } }
                }
            }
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

    /// Create, activity, connection and sorting.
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
                Button("Activity…", systemImage: "bell") { isShowingActivity = true }
                Button("Mark All as Read", systemImage: "checkmark.circle") { session.markAllSeen() }
                    .disabled(attentionCount == 0)
                Toggle("Sort by Activity", systemImage: "arrow.up.arrow.down", isOn: $sortByActivity)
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

    /// Shows only what has something to report; the count of what needs the user rides on it.
    private var activityFilter: some View {
        Button(onlyActivity ? "Show All" : "Show Only Activity", systemImage: onlyActivity ? "eye.fill" : "eye") {
            withAnimation(Motion.fading(.easeOut(duration: 0.2))) { onlyActivity.toggle() }
        }
        .badge(attentionCount)
        .accessibilityValue(attentionCount > 0 ? Text("\(attentionCount) need attention") : Text(""))
    }

    private var isFiltering: Bool { onlyActivity || !query.isEmpty }

    /// The session's windows that pass the search and the activity filter, sorted.
    private func shownWindows(_ item: SessionView) -> [WindowView] {
        let windows = item.windows.filter { window in
            window.layout.blocks.contains { id in session.blocks.first { $0.id == id }.map { isShown($0) } ?? false }
                || !query.isEmpty && window.label.localizedStandardContains(query) && !onlyActivity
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

    /// Passes the search (name, program, directory) and the activity filter.
    private func isShown(_ block: BlockInfo) -> Bool {
        if onlyActivity, !(ledger.needsAttention(block) || block.activity.state == .working || block.activity.state == .blocked) {
            return false
        }
        guard !query.isEmpty else { return true }
        return [block.displayName, block.process, block.pwd].contains { $0.localizedStandardContains(query) }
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
