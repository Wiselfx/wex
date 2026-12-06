import SwiftUI
import WexProtocol

/// The draggable divider between a split's parts. Dragging resizes the panes live; the
/// ratio goes to the server on release. Double tap evens the split. The ratio snaps to
/// even near the middle.
struct SplitHandle: View {
    let divider: LayoutDivider
    let gap: CGFloat
    /// The ratio while dragging, shown before the server has it.
    @Binding var dragging: Double?
    let commit: (Double) -> Void

    /// Each part keeps at least this many points.
    static let minimum: Double = 120
    private static let hitWidth: CGFloat = 20

    var body: some View {
        let bar = divider.bar.cgRect
        let horizontal = divider.direction == .horizontal
        Capsule()
            .fill(dragging != nil ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary.opacity(0.6)))
            .frame(width: horizontal ? 4 : 36, height: horizontal ? 36 : 4)
            .frame(
                width: horizontal ? Self.hitWidth : bar.width,
                height: horizontal ? bar.height : Self.hitWidth
            )
            .contentShape(.rect)
            .hoverEffect(.highlight)
            .position(x: bar.midX, y: bar.midY)
            .gesture(drag(horizontal: horizontal))
            .onTapGesture(count: 2) { commit(0.5) }
            .sensoryFeedback(trigger: dragging == 0.5) { _, even in even ? .alignment : nil }
            .accessibilityElement()
            .accessibilityLabel(horizontal ? LocalizedStringKey("Vertical Divider") : "Horizontal Divider")
            .accessibilityValue(Text(divider.ratio, format: .percent.precision(.fractionLength(0))))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: commit(min(divider.ratio + 0.05, 0.9))
                case .decrement: commit(max(divider.ratio - 0.05, 0.1))
                @unknown default: break
                }
            }
    }

    private func drag(horizontal: Bool) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named(PaneCanvasSpace.name))
            .onChanged { value in
                let position = horizontal ? value.location.x : value.location.y
                let ratio = divider.ratio(at: position, gap: gap, minimum: Self.minimum)
                dragging = abs(ratio - 0.5) < 0.02 ? 0.5 : ratio
            }
            .onEnded { _ in
                if let dragging { commit(dragging) }
            }
    }
}
