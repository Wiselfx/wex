import SwiftUI
import WexProtocol

/// A server's blocks: what runs in each, and what it needs. One section per session window,
/// listing its panes in layout order, then the blocks in no window. Blocks waiting for the
/// user come first when sorted by activity.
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
    @AppStorage("blocks.sortByActivity") private var sortByActivity = true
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
                ForEach(item.windows) { window in
                    Section {
                        rows(sorted(window.layout.blocks.compactMap { id in session.blocks.first { $0.id == id } }))
                    } header: {
                        windowHeader(item, window)
                    }
                }
            }
            let detached = sorted(session.detachedBlocks)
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
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if session.supportsSessions {
                    Menu("New", systemImage: "plus") {
                        Button("New Session", systemImage: "rectangle.stack.badge.plus") {
                            Task { await createSession() }
                        }
                        Button("New Terminal", systemImage: "apple.terminal") {
                            Task { await create() }
                        }
                    } primaryAction: {
                        Task { await createSession() }
                    }
                    .disabled(!isConnected)
                } else {
                    Button("New Terminal", systemImage: "plus") {
                        Task { await create() }
                    }
                    .disabled(!isConnected)
                }
            }
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    isShowingActivity = true
                } label: {
                    Label("Activity", systemImage: "bell")
                }
                .badge(attentionCount)
                .accessibilityValue(attentionCount > 0 ? Text("\(attentionCount) need attention") : Text(""))
            }
            ToolbarItem(placement: .secondaryAction) {
                Toggle("Sort by Activity", systemImage: "arrow.up.arrow.down", isOn: $sortByActivity)
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Mark All as Read", systemImage: "checkmark.circle") { session.markAllSeen() }
                    .disabled(attentionCount == 0)
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Connection Info", systemImage: "antenna.radiowaves.left.and.right") { isShowingConnectionInfo = true }
            }
        }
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

    /// `session · window`, with the session's actions.
    private func windowHeader(_ item: SessionView, _ window: WindowView) -> some View {
        HStack {
            Text(item.windows.count > 1 ? "\(item.label) · \(window.label)" : item.label)
            ActivityDot(state: listedState(window.layout.blocks))
            Spacer()
            Menu("Session Actions", systemImage: "ellipsis") {
                Button("New Window", systemImage: "macwindow.badge.plus") {
                    Task { await newWindow(in: item) }
                }
                Button("Rename Session…", systemImage: "pencil") {
                    renamingSession = item
                    newSessionLabel = item.label
                    isRenamingSession = true
                }
                Button("Close Session…", systemImage: "xmark", role: .destructive) {
                    closingSession = item
                }
            }
            .labelStyle(.iconOnly)
            .textCase(nil)
        }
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
