import SwiftUI
import WexProtocol

/// The rows of one card of the activity view, top to bottom.
struct ActivityCard: View {
    let blocks: [BlockInfo]
    let session: ServerSession
    /// Show each block's session name on its row.
    let showsSession: Bool
    let trays: SwipeTrayController
    let space: Namespace.ID

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                ActivityButton(
                    block: block, session: session, sessionLabel: showsSession ? session.place(of: block.id)?.session.label : nil,
                    position: index, count: blocks.count, trays: trays, space: space
                )
            }
        }
        .animation(Motion.moving(Motion.fold), value: blocks.map(\.id))
    }
}
