/// What to draw for one frame, in cell coordinates and draw order. Every presentation
/// decision lives here (colors through inverse and selection, faint text, wide cells,
/// decorations, cursor shapes), so renderers only turn shapes into pixels.
///
/// Draw order: ``background``, ``backgrounds``, ``glyphs``, ``decorations``, ``cursor``,
/// then ``cursorGlyph`` (the character under a block cursor, in the background color).
public struct FrameLayout: Hashable, Sendable {
    public var columns: Int
    public var rows: Int
    public var background: RGB
    /// Non-default cell backgrounds, merged into runs of equal color.
    public var backgrounds: [CellRect] = []
    public var glyphs: [CellGlyph] = []
    public var decorations: [CellRect] = []
    public var cursor: [CellRect] = []
    public var cursorGlyph: CellGlyph?

    static let faintOpacity: Float = 0.55
    private var minimumContrast: Double = 1
    /// Text colors snapped to: the theme's 16 colors and its foreground; empty: off.
    private var textPalette: [RGB] = []
    private var highlights = HighlightColors()

    /// `minimumContrast` above 1: text colors too close to their background are pushed
    /// toward black or white until they reach that WCAG ratio. `forcesThemePalette`: text
    /// colors are first snapped to the nearest of the theme's 16 colors and foreground, so
    /// programs' own colors (256-color and 24-bit) follow the theme.
    public init(
        rows renderRows: [RenderRow], columns: Int, colors: RenderColors, cursor renderCursor: RenderCursor,
        minimumContrast: Double = 1, forcesThemePalette: Bool = false, highlights: HighlightColors = HighlightColors()
    ) {
        self.columns = columns
        self.minimumContrast = minimumContrast
        if forcesThemePalette { textPalette = Array(colors.palette.prefix(16)) + [colors.foreground] }
        self.highlights = highlights
        self.rows = renderRows.count
        background = colors.background
        for row in renderRows {
            add(row, colors: colors)
        }
        addCursor(renderCursor, rows: renderRows, colors: colors)
    }

    private mutating func add(_ row: RenderRow, colors: RenderColors) {
        var run: CellRect?
        for (column, cell) in row.cells.enumerated() {
            var (foreground, background) = Self.colors(of: cell, in: colors, highlights: highlights)
            if !textPalette.isEmpty { foreground = foreground.nearest(in: textPalette) }
            if minimumContrast > 1 {
                foreground = foreground.ensuringContrast(minimumContrast, against: background ?? colors.background)
            }
            if let background {
                if var current = run, current.color == background, current.column + current.columns == column {
                    current.columns += 1
                    run = current
                } else {
                    if let run { backgrounds.append(run) }
                    run = CellRect(column: column, row: row.y, columns: 1, color: background, opacity: 1, kind: .fill)
                }
            } else if let finished = run {
                backgrounds.append(finished)
                run = nil
            }
            // Spacer cells belong to the wide character before them.
            guard cell.width == .narrow || cell.width == .wide else { continue }
            let width = cell.width == .wide ? 2 : 1
            let opacity: Float = cell.attributes.contains(.faint) ? Self.faintOpacity : 1
            // Spaces draw nothing; skipping them keeps the glyph list short.
            if !cell.scalars.isEmpty, cell.scalars != [" "], !cell.attributes.contains(.invisible) {
                glyphs.append(CellGlyph(
                    column: column, row: row.y, columns: width, text: cell.text,
                    bold: cell.attributes.contains(.bold), italic: cell.attributes.contains(.italic),
                    color: foreground, opacity: opacity
                ))
            }
            func decorate(_ kind: CellRectKind, _ color: RGB) {
                decorations.append(CellRect(column: column, row: row.y, columns: width, color: color, opacity: opacity, kind: kind))
            }
            if cell.underline != .none { decorate(.underline(cell.underline), cell.underlineColor ?? foreground) }
            if cell.attributes.contains(.strikethrough) { decorate(.strikethrough, foreground) }
            if cell.attributes.contains(.overline) { decorate(.overline, foreground) }
        }
        if let run { backgrounds.append(run) }
    }

    private mutating func addCursor(_ renderCursor: RenderCursor, rows: [RenderRow], colors: RenderColors) {
        guard renderCursor.visible, let x = renderCursor.x, let y = renderCursor.y else { return }
        let column = renderCursor.onWideTail ? max(x - 1, 0) : x
        let cell = rows.first { $0.y == y }.flatMap { $0.cells.indices.contains(column) ? $0.cells[column] : nil }
        let width = cell?.width == .wide ? 2 : 1
        let color = colors.cursor ?? colors.foreground
        let kind: CellRectKind = switch renderCursor.shape {
        case .block: .fill
        case .bar: .cursorBar
        case .underline: .cursorUnderline
        case .hollowBlock: .cursorHollow
        }
        cursor.append(CellRect(column: column, row: y, columns: width, color: color, opacity: 1, kind: kind))
        if renderCursor.shape == .block, let cell, !cell.scalars.isEmpty {
            cursorGlyph = CellGlyph(
                column: column, row: y, columns: width, text: cell.text,
                bold: cell.attributes.contains(.bold), italic: cell.attributes.contains(.italic),
                color: highlights.cursorText ?? colors.background, opacity: 1
            )
        }
    }

    /// Foreground and non-default background, with inverse and selection applied. A theme
    /// selection background replaces inversion for selected cells.
    static func colors(of cell: RenderCell, in colors: RenderColors, highlights: HighlightColors = HighlightColors()) -> (RGB, RGB?) {
        let foreground = cell.foreground ?? colors.foreground
        if cell.selected, let background = highlights.selectionBackground {
            return (highlights.selectionForeground ?? foreground, background)
        }
        guard cell.attributes.contains(.inverse) != cell.selected else { return (foreground, cell.background) }
        return (cell.background ?? colors.background, foreground)
    }
}
