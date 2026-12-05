import GhosttyVt

/// The terminal's active selection, set in screen cells. libghostty keeps it attached to its
/// text as output scrolls, and render state marks selected cells, so ``FrameLayout`` shows
/// it with no extra work.
extension Terminal {
    /// Selects the word under `point` (Ghostty's word boundaries). Returns false if there is
    /// no word there.
    @discardableResult
    public func selectWord(at point: CellPoint) -> Bool {
        guard let ref = gridRef(at: point) else { return false }
        var options = GhosttyTerminalSelectWordOptions()
        options.size = MemoryLayout<GhosttyTerminalSelectWordOptions>.size
        options.ref = ref
        var selection = GhosttySelection()
        guard ghostty_terminal_select_word(handle, &options, &selection) == GHOSTTY_SUCCESS else { return false }
        setSelection(&selection)
        return true
    }

    /// Selects text from one cell to another, inclusive, in either order.
    public func select(from start: CellPoint, to end: CellPoint) {
        guard let startRef = gridRef(at: start), let endRef = gridRef(at: end) else { return }
        var selection = GhosttySelection(start: startRef, end: endRef, rectangle: false)
        setSelection(&selection)
    }

    public func clearSelection() {
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_SELECTION, nil)
    }

    public var hasSelection: Bool { activeSelection() != nil }

    public var selectionBounds: SelectionBounds? {
        guard var selection = activeSelection() else { return nil }
        var ordered = GhosttySelection()
        guard ghostty_terminal_selection_ordered(handle, &selection, GHOSTTY_SELECTION_ORDER_FORWARD, &ordered) == GHOSTTY_SUCCESS else {
            return nil
        }
        return SelectionBounds(start: point(of: ordered.start), end: point(of: ordered.end))
    }

    /// The selected text, with soft-wrapped lines joined, or nil without a selection.
    public func selectedText() -> String? {
        guard var selection = activeSelection() else { return nil }
        return try? format(selection: &selection)
    }

    private func activeSelection() -> GhosttySelection? {
        var selection = GhosttySelection()
        guard ghostty_terminal_get(handle, GHOSTTY_TERMINAL_DATA_SELECTION, &selection) == GHOSTTY_SUCCESS else { return nil }
        return selection
    }

    private func setSelection(_ selection: inout GhosttySelection) {
        _ = ghostty_terminal_set(handle, GHOSTTY_TERMINAL_OPT_SELECTION, &selection)
    }

    private func gridRef(at point: CellPoint) -> GhosttyGridRef? {
        var target = GhosttyPoint()
        target.tag = GHOSTTY_POINT_TAG_VIEWPORT
        target.value.coordinate = GhosttyPointCoordinate(x: UInt16(clamping: point.column), y: UInt32(clamping: point.row))
        var ref = GhosttyGridRef()
        guard ghostty_terminal_grid_ref(handle, target, &ref) == GHOSTTY_SUCCESS else { return nil }
        return ref
    }

    private func point(of ref: GhosttyGridRef) -> CellPoint? {
        var ref = ref
        var coordinate = GhosttyPointCoordinate()
        guard ghostty_terminal_point_from_grid_ref(handle, &ref, GHOSTTY_POINT_TAG_VIEWPORT, &coordinate) == GHOSTTY_SUCCESS else {
            return nil
        }
        return CellPoint(column: Int(coordinate.x), row: Int(coordinate.y))
    }
}
