extension TerminalTheme {
    public enum ParseError: Error, Equatable {
        /// A required key (background, foreground) is missing.
        case missing(String)
        case badLine(Int)
    }

    /// Reads a Ghostty theme file (`key = value` lines): `background`, `foreground`,
    /// `cursor-color`, `palette = N=#rrggbb`. Other keys are ignored. Palette entries a
    /// file leaves out take the colors of `fallback`.
    public init(ghostty text: String, name: String, fallback: TerminalTheme = .wexDark) throws(ParseError) {
        var background: RGB?
        var foreground: RGB?
        var cursor: RGB?
        var palette = fallback.palette
        for (number, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let line = raw.trimmed
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            guard let equals = line.firstIndex(of: "=") else { throw .badLine(number + 1) }
            let key = line[..<equals].trimmed
            let value = line[line.index(after: equals)...].trimmed
            switch key {
            case "background": background = RGB(hex: value)
            case "foreground": foreground = RGB(hex: value)
            case "cursor-color": cursor = RGB(hex: value)
            case "palette":
                let parts = value.split(separator: "=", maxSplits: 1)
                guard parts.count == 2, let index = Int(parts[0].trimmed),
                      let color = RGB(hex: parts[1].trimmed) else {
                    throw .badLine(number + 1)
                }
                if palette.indices.contains(index) { palette[index] = color }
            default:
                continue
            }
        }
        guard let background else { throw .missing("background") }
        guard let foreground else { throw .missing("foreground") }
        self.init(name: name, background: background, foreground: foreground, cursor: cursor, palette: palette)
    }
}

extension TerminalTheme {
    /// The theme as a Ghostty theme file, read back by ``init(ghostty:name:fallback:)``.
    public var ghosttyText: String {
        var lines = ["background = \(background.hex)", "foreground = \(foreground.hex)"]
        if let cursor { lines.append("cursor-color = \(cursor.hex)") }
        for (index, color) in palette.enumerated() {
            lines.append("palette = \(index)=\(color.hex)")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

extension RGB {
    /// `#rrggbb`, lowercase.
    public var hex: String {
        let digits = String(UInt32(r) << 16 | UInt32(g) << 8 | UInt32(b), radix: 16)
        return "#" + String(repeating: "0", count: 6 - digits.count) + digits
    }

    /// `#rrggbb` or `rrggbb`.
    public init?(hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(r: UInt8(value >> 16 & 0xFF), g: UInt8(value >> 8 & 0xFF), b: UInt8(value & 0xFF))
    }
}

extension StringProtocol {
    /// Without leading and trailing whitespace.
    var trimmed: String {
        String(drop { $0.isWhitespace }.reversed().drop { $0.isWhitespace }.reversed())
    }
}
