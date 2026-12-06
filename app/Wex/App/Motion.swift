import SwiftUI
import UIKit

/// The app's animations under the Animation setting and the system's Reduce Motion.
///
/// Animation Off: nothing animates. Natural: the same motion, a quarter slower. Reduce Motion: what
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
        case .natural: animation.speed(0.75)
        case .off: nil
        }
    }

    // Kinds of motion. Each change uses the one for what it is, so the app moves alike.

    /// Screens and pages arriving, bars sliding in or out: critically damped, no overshoot.
    static let screen = Animation.spring(response: 0.34, dampingFraction: 1)
    /// A state change inside a view (selection, segments, folding): quick, settles softly.
    static let state = Animation.spring(response: 0.3, dampingFraction: 0.9)
    /// Content appearing, disappearing or swapping in place.
    static let fade = Animation.easeOut(duration: 0.18)
    /// Lists inserting, removing and reordering rows: critically damped, no overshoot.
    static let list = Animation.spring(response: 0.3, dampingFraction: 1)
    /// A floating control (the composer) growing in where it stands: a small bounce.
    static let pop = Animation.spring(duration: 0.32, bounce: 0.2)
    /// Status notices arriving, changing and leaving.
    static let notice = Animation.spring(response: 0.5, dampingFraction: 0.85)
    /// A group of rows folding open or shut, its chevron turning with it.
    static let fold = Animation.easeInOut(duration: 0.28)
}

extension AnyTransition {
    /// `transition`, or a cross-fade under Reduce Motion.
    @MainActor static func moving(_ transition: AnyTransition) -> AnyTransition {
        Motion.isReduced ? .opacity : transition
    }
}
