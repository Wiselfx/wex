import Ghostty
import SwiftUI

/// Gives a list row its enter and exit: it fades in after a short lead (``Motion/rowEnter``) and
/// leaves with ``RowExit``, started later the further down its card it stands, so rows that
/// leave together leave one after another (``RowStagger``).
struct RowExitStagger: ViewModifier {
    /// The row's place among the `count` rows of its card.
    let index: Int
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let delay = RowStagger.delay(index: index, count: count)
        content.transition(
            .asymmetric(
                insertion: AnyTransition.opacity.animation(Motion.fading(Motion.rowEnter)),
                removal: AnyTransition(RowExit(slides: !reduceMotion))
                    .animation(Motion.fading(Motion.rowExit).map { $0.delay(delay) })
            )
        )
    }
}
