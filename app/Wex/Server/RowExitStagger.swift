import SwiftUI

/// Gives a list row the exit of ``RowExit``, started later the further down its section it stands, so
/// rows that leave together leave one after another. The offsets add up to at most
/// ``span`` seconds and are at most ``step`` apart.
struct RowExitStagger: ViewModifier {
    /// The row's place among the `count` rows of its section.
    let index: Int
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Seconds between the starts of neighbouring rows, at most.
    static let step = 0.045
    /// Seconds from the first row's start to the last's, at most.
    static let span = 0.35

    /// Seconds before row `index` of `count` starts leaving.
    static func delay(index: Int, count: Int) -> Double {
        guard count > 1 else { return 0 }
        return Double(index) * min(span / Double(count - 1), step)
    }

    func body(content: Content) -> some View {
        let delay = Self.delay(index: index, count: count)
        content.transition(
            RowExit(slides: !reduceMotion)
                .animation(Motion.fading(Motion.rowExit).map { $0.delay(delay) })
        )
    }
}
