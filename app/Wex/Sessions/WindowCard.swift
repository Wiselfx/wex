import SwiftUI
import WexProtocol

/// A window as a card: its panes drawn to scale with their names and status dots, the
/// focused pane outlined, and the window's label under it.
struct WindowCard: View {
    let window: WindowView
    let blocks: [BlockInfo]
    let isCurrent: Bool

    @Environment(TerminalSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { proxy in
                let geometry = LayoutGeometry(window.layout, width: proxy.size.width, height: proxy.size.height, gap: 3)
                ZStack(alignment: .topLeading) {
                    ForEach(geometry.panes, id: \.block) { pane in
                        paneTile(pane.block)
                            .frame(width: pane.rect.width, height: pane.rect.height)
                            .offset(x: pane.rect.x, y: pane.rect.y)
                    }
                }
            }
            .aspectRatio(4 / 3, contentMode: .fit)
            .padding(4)
            .background(.fill.quaternary, in: .rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2)
            }
            HStack(spacing: 4) {
                Text(window.label)
                    .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                    .lineLimit(1)
                if window.zoomedBlock != nil {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Zoomed")
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private func paneTile(_ id: BlockID) -> some View {
        let block = blocks.first { $0.id == id }
        let isFocused = id == window.focusedBlock
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                ActivityDot(state: block?.activity.state)
                Text(block.map(shownName) ?? "")
                    .font(.caption2)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isFocused ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.background), in: .rect(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(isFocused ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isFocused ? 1.5 : 0.5)
        }
    }

    private func shownName(_ block: BlockInfo) -> String {
        let name = block.displayName(preferringGenerated: settings.prefersGeneratedTitles)
        return name.isEmpty ? String(localized: "Terminal") : name
    }
}
