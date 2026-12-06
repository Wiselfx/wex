import SwiftUI
import WexProtocol

/// A tab's row in a card: swipes to Rename and Close, taps to open its terminal, and holds
/// its context menu. It stands at `position` of `count` rows of its card.
struct TabButton: View {
    let entry: TabEntry
    /// The session of the window; nil for a block in no window.
    let item: SessionView?
    let session: ServerSession
    let position: Int
    let count: Int
    let trays: SwipeTrayController

    @Environment(HomeCommands.self) private var commands
    private let ledger = ActivityLedger.shared

    var body: some View {
        SwipeActionRow(id: entry.id, trays: trays, rename: rename, close: close) {
            CardRow(position: position, count: count) {
                Button {
                    commands.open(entry.block, on: session)
                } label: {
                    TabRow(
                        block: entry.block, panes: entry.panes, needsAttention: needsAttention,
                        isMuted: ledger.isMuted(entry.block), isOpen: session.shownBlock == entry.block.id
                    )
                }
                .buttonStyle(RowPressStyle(position: position, count: count))
                .accessibilityIdentifier("session-tab-\(entry.id)")
                .contextMenu {
                    TabContextMenu(entry: entry, item: item, session: session)
                }
            }
        }
        .modifier(RowExitStagger(index: position, count: count))
    }

    /// Some pane of the window reports something the user has not seen.
    private var needsAttention: Bool {
        guard let window = entry.window else { return ledger.needsAttention(entry.block) }
        let panes = Set(window.layout.blocks)
        return session.blocks.contains { panes.contains($0.id) && ledger.needsAttention($0) }
    }

    private func rename() {
        if let window = entry.window, let item {
            commands.beginRename(window, in: item, on: session)
        } else {
            commands.beginRename(entry.block, on: session)
        }
    }

    private func close() {
        if let window = entry.window, let item {
            commands.close(window, in: item, on: session)
        } else {
            commands.close(entry.block, on: session)
        }
    }
}
