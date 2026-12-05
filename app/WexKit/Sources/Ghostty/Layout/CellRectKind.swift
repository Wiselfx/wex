/// What a solid rectangle in a frame represents; the renderer turns it into pixels using
/// its font metrics (e.g. where the underline sits).
public enum CellRectKind: Hashable, Sendable {
    /// The whole cell area (backgrounds, block cursor).
    case fill
    case underline(UnderlineStyle)
    case strikethrough
    case overline
    case cursorBar
    case cursorUnderline
    case cursorHollow
}
