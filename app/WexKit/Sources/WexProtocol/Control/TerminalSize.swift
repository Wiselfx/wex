/// A terminal's size in cells, and the size of one cell in pixels.
public struct TerminalSize: Hashable, Sendable, Codable {
    public var cols: UInt16
    public var rows: UInt16
    public var cellWidthPx: UInt32
    public var cellHeightPx: UInt32

    public init(cols: UInt16, rows: UInt16, cellWidthPx: UInt32, cellHeightPx: UInt32) {
        self.cols = cols
        self.rows = rows
        self.cellWidthPx = cellWidthPx
        self.cellHeightPx = cellHeightPx
    }

    enum CodingKeys: String, CodingKey {
        case cols, rows
        case cellWidthPx = "cell_width_px"
        case cellHeightPx = "cell_height_px"
    }
}
