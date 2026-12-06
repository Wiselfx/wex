import SwiftUI
import WexProtocol

/// The windows of the shown pane's session as tabs, then New Window and, when panes show
/// one at a time, the shown window's layout in miniature, which steps to the next pane.
struct WindowStrip: View {
    let session: SessionView
    let window: WindowView
    let current: BlockID
    var showsMinimap = true
    /// The server's blocks, for each window's activity dot.
    var blocks: [BlockInfo] = []
    let selectWindow: (WindowView) -> Void
    let newWindow: () -> Void
    let renameWindow: (WindowView) -> Void
    let closeWindow: (WindowView) -> Void
    let nextPane: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 2) {
                        ForEach(session.windows) { item in
                            tab(item)
                                .id(item.id)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .onChange(of: window.id, initial: true) { _, id in
                    withAnimation(Motion.moving(.snappy)) { proxy.scrollTo(id) }
                }
            }
            Button("New Window", systemImage: "plus", action: newWindow)
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
            if showsMinimap, paneCount > 1 {
                Button(action: nextPane) {
                    LayoutMinimap(layout: window.layout, current: current)
                        .frame(width: 30, height: 20)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Next Pane")
                .accessibilityValue(paneValue)
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 2)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
    }

    private var paneCount: Int { window.layout.blocks.count }

    /// The most urgent listed status among the window's panes.
    private func state(of item: WindowView) -> Activity.State? {
        let ids = item.layout.blocks
        return blocks
            .filter { ids.contains($0.id) && ($0.activity.state.flatMap { AlertKind($0) }?.showsInList ?? false) }
            .mostUrgentState
    }

    private var paneValue: String {
        let index = (window.layout.blocks.firstIndex(of: current) ?? 0) + 1
        return String(localized: "Pane \(index) of \(paneCount)")
    }

    private func tab(_ item: WindowView) -> some View {
        let isShown = item.id == window.id
        let panes = item.layout.blocks.count
        return Button {
            selectWindow(item)
        } label: {
            HStack(spacing: 5) {
                if item.id != window.id {
                    ActivityDot(state: state(of: item))
                }
                Text(item.label)
                    .lineLimit(1)
                if panes > 1 {
                    Text(panes, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .font(.subheadline.weight(isShown ? .semibold : .regular))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(isShown ? AnyShapeStyle(.tint.opacity(0.2)) : AnyShapeStyle(.clear), in: .capsule)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Rename Window…", systemImage: "pencil") { renameWindow(item) }
            Button("Close Window", systemImage: "xmark", role: .destructive) { closeWindow(item) }
        }
        .accessibilityAddTraits(isShown ? .isSelected : [])
        .accessibilityHint(panes > 1 ? Text("\(panes) panes") : Text(""))
    }
}
