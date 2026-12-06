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

    /// `animation` for changes that move or resize views and must stay visible without motion:
    /// under Reduce Motion, a cross-fade in place of `animation`.
    @MainActor static func morphing(_ animation: Animation) -> Animation? {
        isReduced ? fading(fade) : styled(animation)
    }

    /// Natural plays everything at this share of Snappy's speed.
    private static let naturalSpeed = 0.75

    private static func styled(_ animation: Animation) -> Animation? {
        switch style {
        case .snappy: animation
        case .natural: animation.speed(naturalSpeed)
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
    /// The close notice arriving or leaving on its own: a small bounce.
    static let noticeIn = Animation.spring(duration: 0.3, bounce: 0.15)
    /// The close notice flying off after a drag toward its edge.
    static let noticeOut = Animation.easeOut(duration: 0.25)
    /// The close notice springing back after a drag that fell short.
    static let noticeReturn = Animation.spring(duration: 0.25, bounce: 0)
    /// A swiped row settling open or shut after the finger lifts: critically damped.
    static let swipeSettle = Animation.spring(duration: 0.3, bounce: 0)
    /// A row leaving the list: slides off and fades, gathering speed (ease-in, quadratic).
    static let rowExit = Animation.timingCurve(0.55, 0.085, 0.68, 0.53, duration: 0.3)
    /// A row entering the list: fades in, slowing, after a short lead. Opacity only.
    static let rowEnter = Animation.easeOut(duration: 0.22).delay(0.12)
    /// A fold chevron turning: a soft spring, a small bounce.
    static let disclosure = Animation.spring(response: 0.5, dampingFraction: 0.85)
    /// The working indicator of a row appearing or leaving. Opacity only.
    static let working = Animation.easeInOut(duration: 0.18)
    /// A group of rows folding open or shut, its chevron turning with it.
    static let fold = Animation.easeInOut(duration: 0.28)
    /// The list swapping between the terminals and the activity view: a soft spring, a small bounce.
    static let swap = Animation.spring(response: 0.5, dampingFraction: 0.85)
    /// Bar chrome changing shape: pieces entering and leaving a glass row, the search field opening.
    static let chrome = Animation.spring(response: 0.5, dampingFraction: 0.85)
    /// A one-line status message changing its text.
    static let capsule = Animation.easeInOut(duration: 0.35)
    /// A one-line status message appearing with its row.
    static let reveal = Animation.easeOut(duration: 0.35)

    /// Pause between one piece of a glass row returning and the next.
    static let chromeStagger = Duration.milliseconds(150)

    // Marquee: one line of text wider than its place scrolls once, linearly, then rests.

    /// Marquee travel in points per second, before the Animation setting.
    static let marqueeSpeed: CGFloat = 22
    /// Seconds a marquee rests at its start before moving.
    static let marqueeHold: TimeInterval = 0.8
    /// Points between the end of a marquee's text and its second copy.
    static let marqueeGap: CGFloat = 14
    /// Points of fade at each edge of a scrolling marquee.
    static let marqueeFade: CGFloat = 5

    /// Whether a marquee may move: neither Reduce Motion nor Animation Off is set.
    static func scrolls(reduceMotion: Bool, style: AnimationStyle) -> Bool {
        !reduceMotion && style != .off
    }

    /// Marquee travel in points per second under `style`; Natural a quarter slower.
    static func marqueeRate(style: AnimationStyle) -> CGFloat {
        style == .natural ? marqueeSpeed * naturalSpeed : marqueeSpeed
    }
}

extension AnyTransition {
    /// `transition`, or a cross-fade under Reduce Motion.
    @MainActor static func moving(_ transition: AnyTransition) -> AnyTransition {
        Motion.isReduced ? .opacity : transition
    }
}
