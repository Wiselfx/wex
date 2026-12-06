import SwiftUI

/// The buttons behind a swiped row: Rename (blue) and Close (red). Shows the rightmost `revealed`
/// points of the tray; it fades and grows while it opens. Past the commit threshold Close widens
/// over Rename.
struct SwipeTray: View {
    let revealed: CGFloat
    let commits: Bool
    let rename: () -> Void
    let close: () -> Void

    var body: some View {
        ZStack(alignment: .trailing) {
            SwipeTrayButton(title: "Rename", systemImage: "pencil", fill: .blue, action: rename)
                .padding(.trailing, SwipeGeometry.endPadding + SwipeGeometry.buttonPitch)
            SwipeTrayButton(
                title: "Close", systemImage: "xmark", fill: .red,
                width: SwipeGeometry.closeWidth(revealed: revealed, commits: commits), action: close
            )
            .padding(.trailing, SwipeGeometry.endPadding)
        }
        .animation(Motion.moving(Motion.swipeSettle), value: commits)
        .scaleEffect(SwipeGeometry.trayScale(revealed: revealed), anchor: .trailing)
        .opacity(SwipeGeometry.trayOpacity(revealed: revealed))
        .frame(width: max(revealed, 0), alignment: .trailing)
        .clipped()
        .allowsHitTesting(revealed > 0)
    }
}
