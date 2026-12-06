/// Columns and rows.
public struct GridSize: Hashable, Sendable, Codable {
    public var cols: UInt16
    public var rows: UInt16

    public init(cols: UInt16, rows: UInt16) {
        self.cols = cols
        self.rows = rows
    }
}
