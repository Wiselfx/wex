import SwiftUI
import WexProtocol

/// The prompts, dialogs and sheets that ``HomeCommands`` raises: renaming, closing a session,
/// a failed request, editing or removing a host, connection info.
struct HomeAlerts: ViewModifier {
    @Bindable var commands: HomeCommands
    @Environment(HostStore.self) private var store
    private let ledger = ActivityLedger.shared

    func body(content: Content) -> some View {
        content
            .alert("Rename Terminal", isPresented: $commands.isRenamingBlock) {
                TextField("Name", text: $commands.blockName)
                Button("Rename", action: commands.commitRenameBlock)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("An empty name shows the program's title.")
            }
            .alert("Rename Window", isPresented: $commands.isRenamingWindow) {
                TextField("Label", text: $commands.windowLabel)
                Button("Rename", action: commands.commitRenameWindow)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("An empty label restores the default.")
            }
            .alert("Rename Session", isPresented: $commands.isRenamingSession) {
                TextField("Label", text: $commands.sessionLabel)
                Button("Rename", action: commands.commitRenameSession)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("An empty label restores the default.")
            }
            .alert("Request Failed", isPresented: $commands.isShowingError) {
            } message: {
                Text(commands.errorMessage)
            }
            .confirmationDialog(
                "Close \(commands.closingItem?.label ?? "")?", isPresented: $commands.isClosingSession,
                titleVisibility: .visible
            ) {
                Button("Close Session", role: .destructive, action: commands.commitCloseSession)
            } message: {
                if let item = commands.closingItem, let session = commands.closingSession {
                    closeMessage(item, on: session)
                }
            }
            .confirmationDialog(
                "Remove \(commands.removingHost?.name ?? "")?", isPresented: isRemoving, titleVisibility: .visible,
                presenting: commands.removingHost
            ) { host in
                Button("Remove Server", role: .destructive) { remove(host) }
            } message: { _ in
                Text("This removes the saved address. Sessions on the server keep running.")
            }
            .sheet(item: $commands.editingHost) { host in
                AddHostView(editing: host)
            }
            .sheet(isPresented: $commands.isShowingConnectionInfo) {
                if let session = commands.infoSession {
                    ConnectionInfoView(session: session)
                }
            }
    }

    private var isRemoving: Binding<Bool> {
        Binding { commands.removingHost != nil } set: { if !$0 { commands.removingHost = nil } }
    }

    private func remove(_ host: SavedHost) {
        guard let index = store.hosts.firstIndex(of: host) else { return }
        store.remove(atOffsets: [index])
        if commands.openTerminal?.host == host.id { commands.openTerminal = nil }
    }

    /// The confirmation text for closing a session: how many terminals end, what state they
    /// are in, and which programs are running.
    private func closeMessage(_ item: SessionView, on session: ServerSession) -> Text {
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
}

extension View {
    /// The prompts and sheets of ``HomeCommands``.
    func homeAlerts(_ commands: HomeCommands) -> some View {
        modifier(HomeAlerts(commands: commands))
    }
}
