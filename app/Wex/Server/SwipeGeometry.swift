import CoreGraphics

/// The measures and rules of a swipe row's tray: sizes, resistance, the commit threshold and what
/// letting go does. Offsets are negative to the left; `revealed` is how much tray shows, positive.
enum SwipeGeometry {
    /// Rename and Close.
    static let actionCount = 2
    /// Diameter of a tray button.
    static let buttonDiameter: CGFloat = 44
    /// Distance between the centres of neighbouring tray buttons.
    static let buttonPitch: CGFloat = 60
    /// Space between the last button and the row's trailing edge.
    static let endPadding: CGFloat = 8
    /// Width of the open tray.
    static let trayWidth = buttonPitch * CGFloat(actionCount) + endPadding
    /// Share of the finger's travel the row follows past the tray or to the right of closed.
    static let resistance: CGFloat = 0.25
    /// Share of the row's width a swipe must pass to run Close.
    static let commitShare: CGFloat = 0.6
    /// Distance past the open tray a swipe must pass to run Close, when that is more.
    static let commitMargin = buttonPitch
    /// Release speed in points per second that opens or closes the tray whatever the distance.
    static let flickVelocity: CGFloat = 300
    /// Vertical travel in points beyond which a touch is a scroll, not a swipe, if it also exceeds the horizontal.
    static let verticalSlop: CGFloat = 4
    /// Share of the open tray's width at which it is fully visible.
    static let trayFadeShare: CGFloat = 0.6
    /// Smallest scale of the tray while it opens.
    static let trayMinimumScale: CGFloat = 0.5

    /// The row's offset for a finger that moved the row to `raw`: it follows 1:1 between closed and
    /// a full swipe, resists to the right of closed and stops at the row's width.
    static func offset(forRaw raw: CGFloat, width: CGFloat) -> CGFloat {
        if raw > 0 { return raw * resistance }
        return max(raw, -width)
    }

    /// How far a swipe must reach to run Close on release.
    static func commitThreshold(width: CGFloat) -> CGFloat {
        max(commitShare * width, trayWidth + commitMargin)
    }

    /// Whether `offset` is far enough that releasing runs Close.
    static func commits(_ offset: CGFloat, width: CGFloat) -> Bool {
        width > 0 && -offset >= commitThreshold(width: width)
    }

    /// Whether the tray rests open after a release that did not commit.
    static func opens(offset: CGFloat, velocity: CGFloat) -> Bool {
        if velocity < -flickVelocity { return true }
        if velocity > flickVelocity { return false }
        return -offset > trayWidth / 2
    }

    /// How far open the tray is, 0 to 1.
    static func progress(revealed: CGFloat) -> CGFloat {
        min(max(revealed / trayWidth, 0), 1)
    }

    /// Opacity of the tray: full once `trayFadeShare` of it is open.
    static func trayOpacity(revealed: CGFloat) -> CGFloat {
        min(progress(revealed: revealed) / trayFadeShare, 1)
    }

    /// Scale of the tray about its trailing edge.
    static func trayScale(revealed: CGFloat) -> CGFloat {
        min(max(progress(revealed: revealed), trayMinimumScale), 1)
    }

    /// Width of the Close button: a circle, or, once the swipe commits, the space the row left
    /// free, less the padding at both ends.
    static func closeWidth(revealed: CGFloat, commits: Bool) -> CGFloat {
        commits ? max(buttonDiameter, revealed - 2 * endPadding) : buttonDiameter
    }
}
