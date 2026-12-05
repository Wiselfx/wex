/// Default colors for a terminal: background, foreground, cursor and the 16 ANSI colors.
/// Programs can still change any of them (OSC 4/10/11/12); a theme sets what they start
/// from and what a reset returns to.
public struct TerminalTheme: Hashable, Sendable, Identifiable {
    public var name: String
    public var background: RGB
    public var foreground: RGB
    public var cursor: RGB?
    /// ANSI colors 0–15.
    public var palette: [RGB]
    /// Selection and cursor-character colors; nil members use inversion.
    public var highlights: HighlightColors

    public var id: String { name }

    public init(
        name: String, background: RGB, foreground: RGB, cursor: RGB? = nil, palette: [RGB],
        highlights: HighlightColors = HighlightColors()
    ) {
        precondition(palette.count == 16, "a theme has 16 ANSI colors")
        self.name = name
        self.background = background
        self.foreground = foreground
        self.cursor = cursor
        self.palette = palette
        self.highlights = highlights
    }

    /// Light themes have a background brighter than mid-grey (relative luminance).
    public var isLight: Bool {
        let (r, g, b) = (Double(background.r), Double(background.g), Double(background.b))
        return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255 > 0.5
    }

    /// The xterm 256-color palette with this theme's 16 colors first: a 6×6×6 color cube
    /// (16–231), then 24 greys (232–255).
    public var fullPalette: [RGB] {
        var colors = palette
        let levels: [UInt8] = [0, 95, 135, 175, 215, 255]
        for r in levels {
            for g in levels {
                for b in levels { colors.append(RGB(r: r, g: g, b: b)) }
            }
        }
        for i in 0..<24 {
            let v = UInt8(8 + i * 10)
            colors.append(RGB(r: v, g: v, b: v))
        }
        return colors
    }
}
