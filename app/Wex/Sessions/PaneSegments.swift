import SwiftUI
import WexProtocol

/// A window's panes as a row of short bars, the shown one long and tinted. With a carousel's
/// ``PaneScroll`` the bars follow the finger: each grows and tints as its page comes into
/// view. A tap shows that pane.
struct PaneSegments: View {
    let panes: [BlockID]
    let shown: BlockID?
    var scroll: PaneScroll?
    let select: (BlockID) -> Void

    private static let short: CGFloat = 7
    private static let long: CGFloat = 18

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(panes.enumerated()), id: \.element) { index, id in
                segment(id, index: index)
            }
        }
    }

    private func segment(_ id: BlockID, index: Int) -> some View {
        let lit = amount(index: index, id: id)
        return Button {
            select(id)
        } label: {
            Capsule()
                .fill(.secondary.opacity(0.5))
                .overlay { Capsule().fill(.tint).opacity(lit) }
                .frame(width: Self.short + (Self.long - Self.short) * lit, height: 7)
                .frame(height: 34)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pane \(index + 1) of \(panes.count)")
        .accessibilityAddTraits(id == shown ? .isSelected : [])
    }

    /// How much of the pane's page is in view: 1 when shown, 0 a page or more away.
    private func amount(index: Int, id: BlockID) -> Double {
        guard let scroll else { return id == shown ? 1 : 0 }
        return max(0, 1 - abs(scroll.progress - Double(index)))
    }
}
