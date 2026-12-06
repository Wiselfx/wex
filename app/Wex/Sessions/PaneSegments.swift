import SwiftUI
import WexProtocol

/// A window's panes as a segmented glass capsule, a segment per pane and a tinted thumb on
/// the shown one. With a carousel's ``PaneScroll`` the thumb follows the pages as they
/// move. A tap shows that pane; a drag scrubs through them, the carousel following the
/// finger (rubber-banding past the ends), and shows the pane under the finger on release.
struct PaneSegments: View {
    let panes: [BlockID]
    let shown: BlockID?
    var scroll: PaneScroll?
    let select: (BlockID) -> Void
    @State private var scrubbed: Int?

    static let segmentWidth: CGFloat = 26
    static let height: CGFloat = 30
    private static let inset: CGFloat = 2
    /// Resistance past the first or last pane, as a scroll view's rubber band.
    private static let rubberBand = 0.55

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(.tint.opacity(0.35))
                .frame(width: Self.segmentWidth, height: Self.height - 2 * Self.inset)
                .offset(x: Self.segmentWidth * thumbPage)
            HStack(spacing: 0) {
                ForEach(Array(panes.enumerated()), id: \.element) { index, id in
                    Text(verbatim: "\(index + 1)")
                        .font(.caption.weight(id == shown ? .semibold : .regular).monospacedDigit())
                        .foregroundStyle(id == shown ? .primary : .secondary)
                        .frame(width: Self.segmentWidth, height: Self.height)
                        .accessibilityElement()
                        .accessibilityLabel("Pane \(index + 1) of \(panes.count)")
                        .accessibilityAddTraits(id == shown ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { select(id) }
                }
            }
        }
        .padding(.horizontal, Self.inset)
        .contentShape(.capsule)
        .gesture(scrub)
        .sensoryFeedback(.selection, trigger: scrubbed)
    }

    /// Where the thumb sits, in segments from the first.
    private var thumbPage: CGFloat {
        if let scroll { return CGFloat(min(max(scroll.progress, 0), Double(panes.count - 1))) }
        return CGFloat(shown.flatMap { panes.firstIndex(of: $0) } ?? 0)
    }

    private var scrub: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let page = Double(value.location.x - Self.inset) / Double(Self.segmentWidth) - 0.5
                let last = Double(panes.count - 1)
                let banded = page < 0 ? page * Self.rubberBand : page > last ? last + (page - last) * Self.rubberBand : page
                if value.translation.width.magnitude > 4 { scroll?.scrub = banded }
                scrubbed = Int(min(max(page.rounded(), 0), last))
            }
            .onEnded { _ in
                let index = scrubbed
                scroll?.scrub = nil
                scrubbed = nil
                if let index, panes.indices.contains(index) { select(panes[index]) }
            }
    }
}
