import Ghostty
import SwiftUI

extension HomeListMetrics.CornerRadii {
    /// The outline of a row of a card: continuous corners, each with its own radius.
    var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: topLeading, bottomLeadingRadius: bottomLeading,
            bottomTrailingRadius: bottomTrailing, topTrailingRadius: topTrailing, style: .continuous
        )
    }
}
