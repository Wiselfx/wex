import SwiftUI
import WexProtocol

/// A window's layout in miniature: one tile per pane at its place, the shown pane in the
/// tint color.
struct LayoutMinimap: View {
    let layout: LayoutNode
    let current: BlockID

    var body: some View {
        GeometryReader { proxy in
            ForEach(layout.blockRects) { pane in
                let frame = CGRect(
                    x: pane.rect.x * proxy.size.width,
                    y: pane.rect.y * proxy.size.height,
                    width: pane.rect.width * proxy.size.width,
                    height: pane.rect.height * proxy.size.height
                ).insetBy(dx: 1, dy: 1)
                RoundedRectangle(cornerRadius: 2)
                    .fill(pane.block == current ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary.opacity(0.4)))
                    .frame(width: max(frame.width, 1), height: max(frame.height, 1))
                    .position(x: frame.midX, y: frame.midY)
            }
        }
        .animation(Motion.moving(Motion.state), value: layout)
        .animation(Motion.moving(Motion.state), value: current)
    }
}
