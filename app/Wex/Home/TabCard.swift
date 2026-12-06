import SwiftUI
import WexProtocol

/// The rows of one card of tabs, top to bottom. Rows below an insertion or a removal move
/// with the fold motion.
struct TabCard: View {
    let entries: [TabEntry]
    /// The session of the windows; nil for blocks in no window.
    let item: SessionView?
    let session: ServerSession
    let trays: SwipeTrayController

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                TabButton(
                    entry: entry, item: item, session: session, position: index, count: entries.count, trays: trays
                )
            }
        }
        .animation(Motion.moving(Motion.fold), value: entries.map(\.id))
    }
}
