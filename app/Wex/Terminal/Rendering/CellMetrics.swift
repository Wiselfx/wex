import CoreGraphics

/// The cell grid in device pixels, and where decorations sit inside a cell.
struct CellMetrics: Equatable {
    let width: Float
    let height: Float
    /// Distance from the cell top to the text baseline.
    let baseline: Float
    /// Line thickness for underlines, strikethrough and the hollow cursor.
    let thickness: Float

    init(font: TerminalFont, scale: CGFloat) {
        width = Float((font.cellWidth * scale).rounded())
        height = Float((font.cellHeight * scale).rounded())
        baseline = Float((font.ascent * scale).rounded())
        thickness = Float(max(1, scale.rounded()))
    }
}
