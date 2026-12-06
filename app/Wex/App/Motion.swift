import SwiftUI
import UIKit

/// The app's animations under the Animation setting and the system's Reduce Motion.
///
/// Animation Off: nothing animates. Natural: eased, a little slower. Reduce Motion: what
/// moves, slides or zooms becomes a cross-fade, and layout changes happen at once.
enum Motion {
    @MainActor static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }

    static var style: AnimationStyle {
        UserDefaults.standard.string(forKey: AnimationStyle.key).flatMap(AnimationStyle.init) ?? .snappy
    }

    /// `animation` for changes that move or resize views.
    @MainActor static func moving(_ animation: Animation) -> Animation? {
        isReduced ? nil : styled(animation)
    }

    /// `animation` for changes that only fade or swap content: kept under Reduce Motion.
    static func fading(_ animation: Animation) -> Animation? {
        styled(animation)
    }

    private static func styled(_ animation: Animation) -> Animation? {
        switch style {
        case .snappy: animation
        case .natural: .smooth(duration: 0.4)
        case .off: nil
        }
    }
}

extension AnyTransition {
    /// `transition`, or a cross-fade under Reduce Motion.
    @MainActor static func moving(_ transition: AnyTransition) -> AnyTransition {
        Motion.isReduced ? .opacity : transition
    }
}
