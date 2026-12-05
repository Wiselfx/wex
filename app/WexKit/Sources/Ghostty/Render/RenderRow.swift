/// One viewport row of a frame.
public struct RenderRow: Hashable, Sendable {
    /// Row index in the viewport, 0 at the top.
    public var y: Int
    /// Stable identity across updates while the row's content is unchanged (for glyph caches).
    public var id: RenderRowID
    public var cells: [RenderCell]
}
