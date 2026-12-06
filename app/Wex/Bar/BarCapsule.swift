import SwiftUI

/// The capsule of a glass row: a search half and a filter half on one piece of glass. The
/// filter half opens a menu of `filter`, which the system morphs out of the capsule.
struct BarCapsule<Filter: View>: View {
    let search: () -> Void
    @ViewBuilder let filter: Filter
    @ScaledMetric(relativeTo: .body) private var size = GlassBar.piece

    var body: some View {
        HStack(spacing: 0) {
            Button(action: search) {
                half(Label("Search", systemImage: "magnifyingglass"))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .accessibilityIdentifier("bar-search")
            Menu {
                filter
            } label: {
                half(Label("Filter", systemImage: "line.3.horizontal.decrease"))
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .accessibilityIdentifier("bar-filter")
        }
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    /// One half: an icon in a square of the piece's height.
    private func half(_ label: Label<Text, Image>) -> some View {
        label
            .labelStyle(.iconOnly)
            .font(.title3)
            .frame(width: size, height: size)
            .contentShape(.rect)
    }
}
