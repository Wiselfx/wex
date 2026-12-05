/// A solid shape spanning `columns` cells starting at (`column`, `row`).
public struct CellRect: Hashable, Sendable {
    public var column: Int
    public var row: Int
    public var columns: Int
    public var color: RGB
    public var opacity: Float
    public var kind: CellRectKind
}
