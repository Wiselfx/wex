/// One cell of a frame, with colors resolved through the palette.
public struct RenderCell: Hashable, Sendable {
    /// The grapheme cluster's code points; empty for blank cells.
    public var scalars: [Unicode.Scalar]
    public var width: CellWidth
    /// nil means the default foreground.
    public var foreground: RGB?
    /// nil means the default background.
    public var background: RGB?
    public var underlineColor: RGB?
    public var attributes: CellAttributes
    public var underline: UnderlineStyle
    public var selected: Bool

    public static let blank = RenderCell(
        scalars: [], width: .narrow, foreground: nil, background: nil, underlineColor: nil,
        attributes: [], underline: .none, selected: false
    )

    public var text: String {
        var s = ""
        s.unicodeScalars.append(contentsOf: scalars)
        return s
    }
}
