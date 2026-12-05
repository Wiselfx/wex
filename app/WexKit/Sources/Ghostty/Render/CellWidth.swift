public enum CellWidth: UInt8, Hashable, Sendable {
    /// One column.
    case narrow
    /// The first column of a two-column character; draw the glyph across both.
    case wide
    /// The second column of a wide character: draw nothing.
    case spacerTail
    /// End-of-line padding where a wide character wrapped to the next row: draw nothing.
    case spacerHead
}
