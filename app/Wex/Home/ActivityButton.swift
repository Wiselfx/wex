import Ghostty
import SwiftUI
import WexProtocol

/// A terminal's row in the activity view: swipes to Rename and Close, taps to open, holds
/// the tab's context menu. The row glides when its terminal changes group.
struct ActivityButton: View {
    let block: BlockInfo
    let session: ServerSession
    /// The name of the block's session, shown when rows are grouped by state.
    let sessionLabel: String?
    let position: Int
    let count: Int
    let trays: SwipeTrayController
    let space: Namespace.ID

    @Environment(HomeCommands.self) private var commands
    private let ledger = ActivityLedger.shared

    var body: some View {
        SwipeActionRow(id: block.id, trays: trays, rename: rename, close: close) {
            CardRow(position: position, count: count) {
                Button {
                    commands.open(block, on: session)
                } label: {
                    ActivityRow(
                        block: block, sessionLabel: sessionLabel, needsAttention: ledger.needsAttention(block),
                        isMuted: ledger.isMuted(block), isOpen: session.shownBlock == block.id
                    )
                    .padding(.horizontal, HomeListMetrics.sideMargin)
                    .padding(.vertical, 8)
                    .frame(minHeight: HomeListMetrics.rowMinHeight)
                    .contentShape(.rect)
                }
                .buttonStyle(RowPressStyle(position: position, count: count))
                .foregroundStyle(.primary)
                .modifier(ActivityRowGlide(block: block.id, namespace: space, isActive: true))
                .accessibilityIdentifier("session-tab-\(block.id.rawValue)")
                .contextMenu {
                    TabContextMenu(entry: TabEntry(block: block, window: nil, panes: 1), item: nil, session: session)
                }
            }
        }
        .modifier(RowExitStagger(index: position, count: count))
    }

    private func rename() {
        commands.beginRename(block, on: session)
    }

    private func close() {
        commands.close(block, on: session)
    }
}
