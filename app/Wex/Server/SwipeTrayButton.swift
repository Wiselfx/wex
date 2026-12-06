import SwiftUI

/// One filled, icon-only button of a swipe tray: a circle, or a pill that grew to the left while the
/// glyph stays at the trailing end.
struct SwipeTrayButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    let fill: Color
    var width = SwipeGeometry.buttonDiameter
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .trailing) {
                Capsule()
                    .fill(fill)
                Label(title, systemImage: systemImage)
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .imageScale(.large)
                    .foregroundStyle(.white)
                    .frame(width: SwipeGeometry.buttonDiameter, height: SwipeGeometry.buttonDiameter)
            }
            .frame(width: width, height: SwipeGeometry.buttonDiameter)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}
