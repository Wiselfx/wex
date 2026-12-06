import SwiftUI
import WexProtocol

/// The long-press menu of a tab: open in a new window, rename, read and mute, close. A tab
/// that is a window renames and closes the window; a block in no window renames and closes
/// the block, and one in a window can leave it (Detach).
struct TabContextMenu: View {
    let entry: TabEntry
    /// The session of the window; nil for a block in no window.
    let item: SessionView?
    let session: ServerSession

    @Environment(HomeCommands.self) private var commands
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @Environment(\.openWindow) private var openWindow
    private let ledger = ActivityLedger.shared

    var body: some View {
        if supportsMultipleWindows {
            Button("Open in New Window", systemImage: "macwindow.badge.plus", action: openInNewWindow)
        }
        if let window = entry.window, let item {
            Button("Rename Window…", systemImage: "pencil") { commands.beginRename(window, in: item, on: session) }
        } else {
            Button("Rename", systemImage: "pencil") { commands.beginRename(entry.block, on: session) }
        }
        if ledger.isMuted(entry.block) {
            Button("Unmute", systemImage: "bell") { session.setMuted(entry.block.id, false) }
        } else {
            if ledger.needsAttention(entry.block) {
                Button("Mark as Read", systemImage: "circle") { session.markSeen(entry.block.id) }
            } else {
                Button("Mark as Unread", systemImage: "circle.fill") { session.markUnread(entry.block.id) }
            }
            Button("Mute", systemImage: "bell.slash") { session.setMuted(entry.block.id, true) }
        }
        if entry.window == nil, session.place(of: entry.block.id) != nil {
            Button("Detach from Window", systemImage: "rectangle.portrait.and.arrow.right") {
                commands.detach(entry.block, on: session)
            }
        }
        if let window = entry.window, let item {
            Button("Close Window", systemImage: "xmark", role: .destructive) { commands.close(window, in: item, on: session) }
        } else {
            Button("Close", systemImage: "xmark", role: .destructive) { commands.close(entry.block, on: session) }
        }
    }

    private func openInNewWindow() {
        openWindow(
            id: TerminalWindow.sceneID,
            value: TerminalWindowTarget(host: session.host.id, block: entry.block.id.rawValue)
        )
    }
}
