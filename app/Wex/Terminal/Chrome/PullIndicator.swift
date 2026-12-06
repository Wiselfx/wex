import SwiftUI

/// The command glyph that follows a pull from the top bar: fades in with the pull, and lights
/// once letting go would open the palette.
struct PullIndicator: View {
    let distance: CGFloat

    var body: some View {
        let progress = min(distance / TopBarPull.threshold, 1)
        let armed = distance >= TopBarPull.threshold
        Image(systemName: "command")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(armed ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            .frame(width: 64, height: 30)
            .glassEffect(armed ? .regular.tint(.accentColor) : .regular, in: .capsule)
            .scaleEffect(0.7 + 0.3 * progress)
            .opacity(progress)
            .offset(y: min(distance * 0.6, 44))
            .animation(Motion.moving(.spring(response: 0.3, dampingFraction: 0.85)), value: armed)
            .accessibilityHidden(true)
    }
}
