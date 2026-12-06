import SwiftUI
import WexProtocol

/// The session's windows as a row of program marks on one glass capsule, the shown window
/// lit, and a New Window button beside it. Sits at the bottom of the terminal screen, above
/// the keyboard while it shows. With one window only the button shows.
struct WindowTaskbar: View {
    let windows: [WindowView]
    let current: WindowID?
    /// The server's blocks: each window's mark and activity.
    let blocks: [BlockInfo]
    let select: (WindowView) -> Void
    let newWindow: () -> Void
    let renameWindow: (WindowView) -> Void
    let closeWindow: (WindowView) -> Void
    @Namespace private var selection

    static let height: CGFloat = 40

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if windows.count > 1 {
                    HStack(spacing: 2) {
                        ForEach(windows) { window in
                            item(window)
                        }
                    }
                    .padding(3)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                Button("New Window", systemImage: "plus", action: newWindow)
                    .labelStyle(.iconOnly)
                    .font(.footnote.weight(.semibold))
                    .frame(width: 34, height: 34)
                    .contentShape(.circle)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .buttonStyle(.plain)
            }
        }
        .frame(height: Self.height)
        .animation(Motion.moving(.spring(response: 0.3, dampingFraction: 0.9)), value: current)
        .animation(Motion.moving(.spring(response: 0.3, dampingFraction: 0.9)), value: windows.map(\.id))
    }

    private func item(_ window: WindowView) -> some View {
        let isShown = window.id == current
        let block = blocks.first { $0.id == window.focusedBlock }
        return Button {
            select(window)
        } label: {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let block {
                        ProgramIcon(block: block, size: 15)
                    } else {
                        Image(systemName: "apple.terminal").font(.caption)
                    }
                }
                .frame(width: 30, height: 28)
                .background {
                    if isShown {
                        Capsule()
                            .fill(.tint.opacity(0.25))
                            .matchedGeometryEffect(id: "shown", in: selection)
                    }
                }
                if !isShown {
                    ActivityDot(state: state(of: window))
                        .offset(x: -3, y: 3)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Rename Window…", systemImage: "pencil") { renameWindow(window) }
            Button("Close Window", systemImage: "xmark", role: .destructive) { closeWindow(window) }
        }
        .accessibilityLabel(window.label)
        .accessibilityAddTraits(isShown ? .isSelected : [])
        .accessibilityHint(window.layout.blocks.count > 1 ? Text("\(window.layout.blocks.count) panes") : Text(""))
    }

    /// The most urgent listed status among the window's panes.
    private func state(of window: WindowView) -> Activity.State? {
        let ids = window.layout.blocks
        return blocks
            .filter { ids.contains($0.id) && ($0.activity.state.flatMap { AlertKind($0) }?.showsInList ?? false) }
            .mostUrgentState
    }
}
