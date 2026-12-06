import Foundation

/// The measures and rules of the home list: the card that holds a session's rows, the row,
/// the session heading. Pure, so they are tested without rendering. Sizes are points.
///
/// A card is the rows of one session. Its outer corners are round, its inner joins square:
/// the first row rounds the top two corners, the last the bottom two, a lone row all four.
public enum HomeListMetrics {
    /// The four corner radii of one row of a card.
    public struct CornerRadii: Equatable, Sendable {
        public var topLeading: Double
        public var topTrailing: Double
        public var bottomLeading: Double
        public var bottomTrailing: Double

        public init(topLeading: Double, topTrailing: Double, bottomLeading: Double, bottomTrailing: Double) {
            self.topLeading = topLeading
            self.topTrailing = topTrailing
            self.bottomLeading = bottomLeading
            self.bottomTrailing = bottomTrailing
        }
    }

    /// Space between the card and each side of the screen; the same for headings.
    public static let sideMargin = 16.0
    /// Radius of a card's outer corners.
    public static let cardRadius = 25.0
    /// Least height of a tab row and of a session state row.
    public static let rowMinHeight = 52.0
    /// Side of the square tile that holds a tab's program mark.
    public static let tileSize = 32.0
    /// Side of every tappable control in a heading.
    public static let hitSize = 44.0
    /// Gap between the elements of a tab row.
    public static let rowSpacing = 12.0
    /// Distance from a row's leading edge to its separator: it starts under the title.
    public static let separatorLeadingInset = 61.0
    /// Distance from a row's trailing edge to the end of its separator.
    public static let separatorTrailingInset = 20.0
    /// Thickness of a separator.
    public static let separatorThickness = 1.0
    /// The fold chevron's turn in degrees: pointing right when folded, down when open.
    public static func chevronAngle(isFolded: Bool) -> Double {
        isFolded ? 0 : 90
    }

    /// Space above a session heading that follows a host header directly.
    public static let firstHeadingTop = 6.0
    /// Space above every later session heading.
    public static let laterHeadingTop = 30.0
    /// Space below a heading; negative, so the card sits close to it.
    public static let headingBottom = -4.0
    /// Share of the primary colour laid over a pressed row.
    public static let pressedOpacity = 0.1

    /// The radii of row `position` (0 first) of a card of `count` rows. A card of one row, or
    /// of none, rounds all four corners.
    public static func cornerRadii(position: Int, count: Int) -> CornerRadii {
        let isFirst = position <= 0 || count <= 1
        let isLast = position >= count - 1 || count <= 1
        let top = isFirst ? cardRadius : 0
        let bottom = isLast ? cardRadius : 0
        return CornerRadii(topLeading: top, topTrailing: top, bottomLeading: bottom, bottomTrailing: bottom)
    }

    /// Whether row `position` of `count` draws a separator: every row but the last.
    public static func showsSeparator(position: Int, count: Int) -> Bool {
        position < count - 1
    }

    /// Space above a session heading: less for the first under its host.
    public static func headingTop(isFirst: Bool) -> Double {
        isFirst ? firstHeadingTop : laterHeadingTop
    }
}
