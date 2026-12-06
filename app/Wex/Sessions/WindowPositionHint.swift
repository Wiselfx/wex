import SwiftUI
import WexProtocol

/// Where the shown window sits among the session's windows: a block per window, the shown
/// one tinted. Shown briefly after switching windows.
struct WindowPositionHint: View {
    let windows: [WindowView]
    let current: WindowID?

    var body: some View {
        HStack(spacing: 3) {
            ForEach(windows) { window in
                RoundedRectangle(cornerRadius: 3)
                    .fill(window.id == current ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary.opacity(0.45)))
                    .frame(width: 14, height: 22)
            }
        }
        .padding(5)
        .glassEffect(.regular, in: .rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}
