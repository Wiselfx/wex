import CoreGraphics

/// Measures of the glass row at the foot of a list screen. Sizes scale with Dynamic Type
/// from these bases.
enum GlassBar {
    /// Height of every piece, and width of a round one; a capsule of two halves is twice it.
    static let piece: CGFloat = 48
    /// Space between the screen edge and the row.
    static let inset: CGFloat = 28
    /// Space between the screen edge and a row that is a search field.
    static let searchInset: CGFloat = 12
    /// Space between neighbouring pieces.
    static let gap: CGFloat = 12
    /// Space above the row.
    static let top: CGFloat = 8
    /// Space below the row at rest.
    static let bottom: CGFloat = 6
    /// Space between a search field and the keyboard.
    static let keyboardGap: CGFloat = 8
}
