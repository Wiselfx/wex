/// One grapheme to draw at (`column`, `row`), one or two cells wide.
public struct CellGlyph: Hashable, Sendable {
    public var column: Int
    public var row: Int
    public var columns: Int
    public var text: String
    public var bold: Bool
    public var italic: Bool
    public var color: RGB
    public var opacity: Float
}
