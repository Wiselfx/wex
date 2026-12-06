import Ghostty
import SwiftUI

/// The pressed look of a row of a card: the primary colour at 10% over the row's shape, with
/// no animation, in and out.
struct RowPressStyle: ButtonStyle {
    /// The row's place in its card, for its corners.
    let position: Int
    let count: Int

    /// Opacity of the pressed overlay.
    static let overlayOpacity = HomeListMetrics.pressedOpacity

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                HomeListMetrics.cornerRadii(position: position, count: count).shape
                    .fill(Color.primary.opacity(Self.overlayOpacity))
                    .opacity(configuration.isPressed ? 1 : 0)
                    .transaction { $0.animation = nil }
                    .allowsHitTesting(false)
            }
    }
}
