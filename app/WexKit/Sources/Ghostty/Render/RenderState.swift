import GhosttyVt

/// A copy of everything needed to draw one frame of a ``Terminal``.
///
/// Call ``update(from:)`` (needs the terminal briefly), then read ``colors``, ``cursor`` and
/// ``rows(onlyDirty:)`` without touching the terminal, and ``markClean()`` after the frame
/// is fully drawn. Updates only ever add dirtiness; cleaning is the renderer's job.
public final class RenderState {
    private let state: OpaquePointer
    private var rowIterator: OpaquePointer
    private var rowCells: OpaquePointer
    private var codepoints = [UInt32](repeating: 0, count: 16)

    public init() throws(GhosttyError) {
        var state: OpaquePointer?
        try check(ghostty_render_state_new(nil, &state), "render_state_new")
        var iterator: OpaquePointer?
        let iteratorResult = ghostty_render_state_row_iterator_new(nil, &iterator)
        var cells: OpaquePointer?
        let cellsResult = ghostty_render_state_row_cells_new(nil, &cells)
        guard let state, let iterator, let cells else {
            if let cells { ghostty_render_state_row_cells_free(cells) }
            if let iterator { ghostty_render_state_row_iterator_free(iterator) }
            if let state { ghostty_render_state_free(state) }
            let failure = [iteratorResult, cellsResult].first { $0 != GHOSTTY_SUCCESS } ?? GHOSTTY_OUT_OF_MEMORY
            throw GhosttyError(failure, "render_state_new")
        }
        self.state = state
        self.rowIterator = iterator
        self.rowCells = cells
    }

    deinit {
        ghostty_render_state_row_cells_free(rowCells)
        ghostty_render_state_row_iterator_free(rowIterator)
        ghostty_render_state_free(state)
    }

    /// Captures the terminal's current frame and reports what changed since the last clean.
    @discardableResult
    public func update(from terminal: Terminal) throws(GhosttyError) -> RenderDirty {
        try check(ghostty_render_state_update(state, terminal.handle), "render_state_update")
        return dirty
    }

    public var dirty: RenderDirty {
        var value = GHOSTTY_RENDER_STATE_DIRTY_FULL
        _ = ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_DIRTY, &value)
        return switch value {
        case GHOSTTY_RENDER_STATE_DIRTY_FALSE: .clean
        case GHOSTTY_RENDER_STATE_DIRTY_PARTIAL: .partial
        default: .full
        }
    }

    /// Clears the frame-level and per-row dirty state after a complete draw.
    public func markClean() {
        _ = ghostty_render_state_clean(state)
    }

    public var cols: Int { Int(value(GHOSTTY_RENDER_STATE_DATA_COLS, default: UInt16(0))) }
    public var rows: Int { Int(value(GHOSTTY_RENDER_STATE_DATA_ROWS, default: UInt16(0))) }

    public var colors: RenderColors {
        var c = GhosttyRenderStateColors()
        c.size = MemoryLayout<GhosttyRenderStateColors>.size
        _ = ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_COLORS, &c)
        let palette = withUnsafeBytes(of: c.palette) { raw in
            raw.bindMemory(to: GhosttyColorRgb.self).map(RGB.init)
        }
        return RenderColors(
            background: RGB(c.background),
            foreground: RGB(c.foreground),
            cursor: c.cursor_has_value ? RGB(c.cursor) : nil,
            palette: palette
        )
    }

    public var cursor: RenderCursor {
        var c = GhosttyRenderStateCursor()
        c.size = MemoryLayout<GhosttyRenderStateCursor>.size
        _ = ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_CURSOR, &c)
        let shape: CursorShape = switch c.visual_style {
        case GHOSTTY_CURSOR_STYLE_BAR: .bar
        case GHOSTTY_CURSOR_STYLE_UNDERLINE: .underline
        case GHOSTTY_CURSOR_STYLE_BLOCK_HOLLOW: .hollowBlock
        default: .block
        }
        return RenderCursor(
            shape: shape,
            visible: c.visible,
            blinking: c.blinking,
            x: c.viewport_has_value ? Int(c.viewport_x) : nil,
            y: c.viewport_has_value ? Int(c.viewport_y) : nil,
            onWideTail: c.wide_tail,
            passwordInput: c.password_input
        )
    }

    /// The frame's rows, top to bottom; with `onlyDirty`, just the rows that changed.
    public func rows(onlyDirty: Bool) -> [RenderRow] {
        var result: [RenderRow] = []
        guard ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &rowIterator) == GHOSTTY_SUCCESS else {
            return result
        }
        while true {
            var y: UInt16 = 0
            if onlyDirty {
                guard ghostty_render_state_row_iterator_next_dirty(rowIterator, &y) else { break }
            } else {
                guard ghostty_render_state_row_iterator_next(rowIterator) else { break }
                _ = ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_VIEWPORT_Y, &y)
            }
            result.append(currentRow(y: Int(y)))
        }
        return result
    }

    private func currentRow(y: Int) -> RenderRow {
        var id = GhosttyRenderStateRowId()
        _ = ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_ID, &id)
        var cells: [RenderCell] = []
        cells.reserveCapacity(cols)
        if ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, &rowCells) == GHOSTTY_SUCCESS {
            while ghostty_render_state_row_cells_next(rowCells) {
                cells.append(currentCell())
            }
        }
        var raw: GhosttyRow = 0
        var wraps = false
        if ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_RAW, &raw) == GHOSTTY_SUCCESS {
            _ = ghostty_row_get(raw, GHOSTTY_ROW_DATA_WRAP, &wraps)
        }
        return RenderRow(y: y, id: RenderRowID(high: id.bits.0, low: id.bits.1), cells: cells, wraps: wraps)
    }

    private func currentCell() -> RenderCell {
        var cell = RenderCell.blank
        var raw: GhosttyCell = 0
        if cellValue(GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &raw) {
            var wide = GHOSTTY_CELL_WIDE_NARROW
            _ = ghostty_cell_get(raw, GHOSTTY_CELL_DATA_WIDE, &wide)
            cell.width = switch wide {
            case GHOSTTY_CELL_WIDE_WIDE: .wide
            case GHOSTTY_CELL_WIDE_SPACER_TAIL: .spacerTail
            case GHOSTTY_CELL_WIDE_SPACER_HEAD: .spacerHead
            default: .narrow
            }
        }
        cell.scalars = graphemes()
        var rgb = GhosttyColorRgb()
        if cellValue(GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR, &rgb) { cell.foreground = RGB(rgb) }
        if cellValue(GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR, &rgb) { cell.background = RGB(rgb) }
        var selected = false
        if cellValue(GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_SELECTED, &selected) { cell.selected = selected }
        var styled = false
        if cellValue(GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_HAS_STYLING, &styled), styled {
            var style = GhosttyStyle()
            if ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &style) == GHOSTTY_SUCCESS {
                cell.attributes = CellAttributes(rawValue: style.flags & CellAttributes.knownBits)
                cell.underline = UnderlineStyle(styleFlags: style.flags)
                cell.underlineColor = resolve(style.underline_color)
            }
        }
        return cell
    }

    private func graphemes() -> [Unicode.Scalar] {
        var count: UInt32 = 0
        guard cellValue(GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_LEN, &count), count > 0 else { return [] }
        if codepoints.count < Int(count) {
            codepoints = [UInt32](repeating: 0, count: Int(count))
        }
        let length: Int = codepoints.withUnsafeMutableBufferPointer { storage in
            var buffer = GhosttyCodepointBuffer(ptr: storage.baseAddress, cap: storage.count, len: 0)
            guard ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_BUF, &buffer) == GHOSTTY_SUCCESS else {
                return 0
            }
            return min(buffer.len, storage.count)
        }
        return codepoints.prefix(length).compactMap(Unicode.Scalar.init)
    }

    private func resolve(_ color: GhosttyStyleColor) -> RGB? {
        switch UInt32(color.tag) {
        case GHOSTTY_STYLE_COLOR_RGB.rawValue:
            return RGB(color.value.rgb)
        case GHOSTTY_STYLE_COLOR_PALETTE.rawValue:
            let palette = colors.palette
            let index = Int(color.value.palette)
            return palette.indices.contains(index) ? palette[index] : nil
        default:
            return nil
        }
    }

    private func cellValue<T: BitwiseCopyable>(_ key: GhosttyRenderStateRowCellsData, _ out: inout T) -> Bool {
        ghostty_render_state_row_cells_get(rowCells, key, &out) == GHOSTTY_SUCCESS
    }

    private func value<T: BitwiseCopyable>(_ key: GhosttyRenderStateData, default fallback: T) -> T {
        var out = fallback
        guard ghostty_render_state_get(state, key, &out) == GHOSTTY_SUCCESS else { return fallback }
        return out
    }
}
