/// Theme colors for the selection and the character under a block cursor. Nil: the
/// selection inverts the cell's colors; the cursor's character takes the background color.
public struct HighlightColors: Hashable, Sendable {
    public var selectionBackground: RGB?
    public var selectionForeground: RGB?
    public var cursorText: RGB?

    public init(selectionBackground: RGB? = nil, selectionForeground: RGB? = nil, cursorText: RGB? = nil) {
        self.selectionBackground = selectionBackground
        self.selectionForeground = selectionForeground
        self.cursorText = cursorText
    }
}
