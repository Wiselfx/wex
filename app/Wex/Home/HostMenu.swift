import Ghostty
import SwiftUI

/// The ellipsis menu of a host header: create, edit, reconnect, connection info, remove.
/// Creating shows only while the server is connected, New Session only if it has sessions.
struct HostMenu: View {
    let host: SavedHost
    /// Nil until the hub has started the host's session.
    let session: ServerSession?

    @Environment(HomeCommands.self) private var commands
    @Environment(HostStore.self) private var store
    private let ledger = ActivityLedger.shared

    var body: some View {
        Menu {
            if let session, session.state.isConnected {
                Section {
                    if session.supportsSessions {
                        Button("New Session", systemImage: "rectangle.stack.badge.plus") { commands.createSession(on: session) }
                    }
                    Button("New Terminal", systemImage: "apple.terminal") { commands.createTerminal(on: session) }
                }
            }
            Section {
                Button("Edit Host", systemImage: "pencil") { commands.editingHost = host }
                Button("Reconnect", systemImage: "arrow.clockwise") { session?.reconnectNow() }
                if let session {
                    Button("Connection Info", systemImage: "antenna.radiowaves.left.and.right") {
                        commands.showConnectionInfo(of: session)
                    }
                    Button("Mark All as Read", systemImage: "checkmark.circle", action: session.markAllSeen)
                        .disabled(!session.blocks.contains { ledger.needsAttention($0) })
                }
            }
            if let index = store.hosts.firstIndex(of: host), store.hosts.count > 1 {
                Section {
                    if index > 0 {
                        Button("Move Up", systemImage: "arrow.up") { store.move(fromOffsets: [index], toOffset: index - 1) }
                    }
                    if index < store.hosts.count - 1 {
                        Button("Move Down", systemImage: "arrow.down") { store.move(fromOffsets: [index], toOffset: index + 2) }
                    }
                }
            }
            Section {
                Button("Remove Server…", systemImage: "trash", role: .destructive) { commands.removingHost = host }
            }
        } label: {
            Label("More actions for \(host.name)", systemImage: "ellipsis")
                .labelStyle(.iconOnly)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: HomeListMetrics.hitSize, height: HomeListMetrics.hitSize)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .menuOrder(.fixed)
        .accessibilityIdentifier("host-menu-\(host.id.uuidString)")
    }
}
