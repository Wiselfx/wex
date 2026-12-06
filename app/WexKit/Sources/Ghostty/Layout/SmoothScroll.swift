/// Pixel-smooth scrolling over a viewport that moves in whole rows.
///
/// The terminal shows rows `top ..< top + count` (``TerminalScrollbar/offset`` space). A
/// scroll position between rows is drawn as the nearest whole-row viewport shifted by the
/// fraction, plus one edge row to fill the strip the shift uncovers. libghostty renders only
/// the viewport, so the edge row comes from recently captured rows: while scrolling, the
/// row entering at an edge was in view a moment earlier.
///
/// Positions outside `0 ... maxTop` (overscroll) shift the viewport past its end; the
/// uncovered strip shows the background.
public struct SmoothScroll: Sendable {
    /// Where to put the viewport and how far to shift the drawing.
    public struct Placement: Hashable, Sendable {
        /// Viewport top row to scroll the terminal to.
        public var top: Int
        /// Rows to shift the drawing up; negative shifts it down.
        public var shift: Double
        /// The extra row to draw, absolute index, if one was captured.
        public var edge: Int?

        public init(top: Int, shift: Double, edge: Int?) {
            self.top = top
            self.shift = shift
            self.edge = edge
        }
    }

    private var captured: [Int: RenderRow] = [:]

    public init() {}

    /// Placement for `position` (fractional top row) in a viewport of `count` rows whose
    /// top can range over `0 ... maxTop`.
    public func place(position: Double, count: Int, maxTop: Int) -> Placement {
        let maxTop = max(maxTop, 0)
        let below = min(max(Int(position.rounded(.down)), 0), maxTop)
        let belowShift = position - Double(below)
        if belowShift > 0, belowShift < 1, captured[below + count] != nil {
            return Placement(top: below, shift: belowShift, edge: below + count)
        }
        let above = min(max(Int(position.rounded(.up)), 0), maxTop)
        let aboveShift = position - Double(above)
        if aboveShift < 0, aboveShift > -1, captured[above - 1] != nil {
            return Placement(top: above, shift: aboveShift, edge: above - 1)
        }
        return Placement(top: below, shift: belowShift, edge: nil)
    }

    /// Records the viewport rows just captured with the viewport at `top`, and forgets rows
    /// far from it.
    public mutating func store(_ rows: [RenderRow], top: Int) {
        for row in rows {
            captured[top + row.y] = row
        }
        let keep = (top - 2 * rows.count) ... (top + 3 * rows.count)
        if captured.count > 5 * rows.count {
            captured = captured.filter { keep.contains($0.key) }
        }
    }

    /// The rows to draw: the viewport plus the placement's edge row, renumbered relative to
    /// the viewport (`-1` above, `count` below).
    public func rows(_ viewport: [RenderRow], placement: Placement) -> [RenderRow] {
        guard let edge = placement.edge, var row = captured[edge] else { return viewport }
        row.y = edge - placement.top
        return row.y < 0 ? [row] + viewport : viewport + [row]
    }

    /// Captured rows no longer match the terminal (content moved, resize, new terminal).
    public mutating func forget() {
        captured.removeAll()
    }

    /// Output can change only rows from `row` on (the active area); history rows above it
    /// stay valid, so a scroll through history keeps its edge rows while output streams.
    public mutating func forget(from row: Int) {
        captured = captured.filter { $0.key < row }
    }
}
