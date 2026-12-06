import SwiftUI

/// A list row that swipes left to show Rename and Close, in place of the system's swipe actions.
///
/// The row follows the finger; the tray shows behind it (``SwipeTray``). Letting go opens the tray,
/// closes it, or, past the commit threshold, runs Close (``SwipeGeometry``). A tap on an open row
/// closes the tray; so does another row's swipe or a scroll, through `trays`. Rename and Close are
/// also accessibility actions on the row. The haptic is one medium tap each time a drag enters or
/// leaves the commit zone.
struct SwipeActionRow<Content: View>: View {
    /// Names the row among those that share `trays`.
    let id: AnyHashable
    let trays: SwipeTrayController
    let rename: () -> Void
    let close: () -> Void
    @ViewBuilder let content: Content

    @State private var offset: CGFloat = 0
    @State private var origin: CGFloat = 0
    @State private var width: CGFloat = 0
    @State private var isDragging = false
    @State private var commits = false

    var body: some View {
        content
            .accessibilityAction(named: "Rename", rename)
            .accessibilityAction(named: "Close", close)
            .allowsHitTesting(offset == 0)
            .offset(x: offset)
            .overlay {
                if offset != 0 {
                    Color.clear
                        .contentShape(.rect)
                        .onTapGesture(perform: closeTray)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .trailing) {
                SwipeTray(revealed: -offset, commits: commits, rename: renameFromTray, close: closeFromTray)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .gesture(
                SwipePan(began: began, changed: changed, ended: ended(velocity:), cancelled: cancelled)
            )
            .sensoryFeedback(.impact(weight: .medium), trigger: commits) { _, _ in isDragging }
            .onChange(of: trays.openRow) { _, open in
                if open != id, !isDragging, offset != 0 { settle(to: 0) }
            }
    }

    private func began() {
        isDragging = true
        origin = offset
        if !trays.isOpen(id) { trays.close() }
    }

    private func changed(_ translation: CGFloat) {
        offset = SwipeGeometry.offset(forRaw: origin + translation, width: width)
        commits = SwipeGeometry.commits(offset, width: width)
    }

    private func ended(velocity: CGFloat) {
        isDragging = false
        if commits, velocity <= SwipeGeometry.flickVelocity {
            closeFromTray()
            return
        }
        let opens = SwipeGeometry.opens(offset: offset, velocity: velocity)
        if opens { trays.open(id) } else if trays.isOpen(id) { trays.close() }
        settle(to: opens ? -SwipeGeometry.trayWidth : 0)
    }

    private func cancelled() {
        isDragging = false
        settle(to: trays.isOpen(id) ? -SwipeGeometry.trayWidth : 0)
    }

    private func closeTray() {
        if trays.isOpen(id) { trays.close() }
        settle(to: 0)
    }

    private func renameFromTray() {
        closeTray()
        rename()
    }

    /// The row returns to rest at once; it leaves the list when the server answers.
    private func closeFromTray() {
        closeTray()
        close()
    }

    private func settle(to target: CGFloat) {
        commits = false
        withAnimation(Motion.moving(Motion.swipeSettle)) { offset = target }
    }
}
