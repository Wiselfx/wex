/// Text attributes of a cell (bit values match libghostty's `GHOSTTY_STYLE_FLAG_*`).
public struct CellAttributes: OptionSet, Hashable, Sendable {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static let bold = CellAttributes(rawValue: 1 << 0)
    public static let italic = CellAttributes(rawValue: 1 << 1)
    public static let faint = CellAttributes(rawValue: 1 << 2)
    public static let blink = CellAttributes(rawValue: 1 << 3)
    public static let inverse = CellAttributes(rawValue: 1 << 4)
    public static let invisible = CellAttributes(rawValue: 1 << 5)
    public static let strikethrough = CellAttributes(rawValue: 1 << 6)
    public static let overline = CellAttributes(rawValue: 1 << 7)

    static let knownBits: UInt16 = 0xFF
}
