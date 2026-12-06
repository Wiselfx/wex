import SwiftUI
import WexProtocol

/// A canvas pane's title bar: tap focuses, double tap zooms, drag moves the pane onto
/// another, and the menu holds the pane's actions.
struct PaneHeader: View {
    let block: BlockID
    let title: String
    let isFocused: Bool
    let isZoomed: Bool
    let act: (PaneAction) -> Void

    static let height: CGFloat = 30

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(isFocused ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear))
                .frame(width: 6, height: 6)
            Text(title)
                .font(.caption)
                .fontWeight(isFocused ? .semibold : .regular)
                .foregroundStyle(isFocused ? .primary : .secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            Button(isZoomed ? LocalizedStringKey("Restore Layout") : "Zoom Pane", systemImage: isZoomed ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                act(.toggleZoom(block))
            }
            .labelStyle(.iconOnly)
            .frame(width: 32, height: Self.height)
            .contentShape(.rect)
            .hoverEffect(.highlight)
            Menu("Pane Actions", systemImage: "ellipsis") {
                Button("Split Right", systemImage: "rectangle.split.2x1") { act(.split(block, .horizontal)) }
                Button("Split Down", systemImage: "rectangle.split.1x2") { act(.split(block, .vertical)) }
                Button(isZoomed ? LocalizedStringKey("Restore Layout") : "Zoom Pane", systemImage: "arrow.up.left.and.arrow.down.right") {
                    act(.toggleZoom(block))
                }
                Button("Detach Pane", systemImage: "rectangle.portrait.and.arrow.right") { act(.detach(block)) }
                Divider()
                Button("Close Pane", systemImage: "xmark", role: .destructive) { act(.close(block)) }
            }
            .labelStyle(.iconOnly)
            .frame(width: 32, height: Self.height)
            .contentShape(.rect)
            .hoverEffect(.highlight)
        }
        .font(.caption)
        .padding(.leading, 10)
        .padding(.trailing, 2)
        .frame(height: Self.height)
        .background(.bar)
        .contentShape(.rect)
        .onTapGesture(count: 2) { act(.toggleZoom(block)) }
        // Focus at once, without waiting to rule out a double tap.
        .simultaneousGesture(TapGesture().onEnded { act(.focus(block)) })
        .draggable(block.rawValue) {
            Label(title, systemImage: "rectangle.on.rectangle")
                .font(.callout)
                .padding(10)
                .background(.regularMaterial, in: .rect(cornerRadius: 10))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityValue(isFocused ? Text("Focused") : Text(""))
        .accessibilityAction(named: "Focus") { act(.focus(block)) }
    }
}
