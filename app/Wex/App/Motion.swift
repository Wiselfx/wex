import SwiftUI
import UIKit

/// The system's Reduce Motion setting for animations that move, slide or zoom: under it,
/// transitions become cross-fades and layout changes happen at once.
enum Motion {
    @MainActor static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }

    /// `animation` for changes that move or resize views; none under Reduce Motion.
    @MainActor static func moving(_ animation: Animation) -> Animation? {
        isReduced ? nil : animation
    }
}

extension AnyTransition {
    /// `transition`, or a cross-fade under Reduce Motion.
    @MainActor static func moving(_ transition: AnyTransition) -> AnyTransition {
        Motion.isReduced ? .opacity : transition
    }
}
