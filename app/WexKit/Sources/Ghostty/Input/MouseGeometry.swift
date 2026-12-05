/// Surface and cell size in pixels, for mouse position reports.
public struct MouseGeometry: Hashable, Sendable {
    public var screenWidth: UInt32
    public var screenHeight: UInt32
    public var cellWidth: UInt32
    public var cellHeight: UInt32

    public init(screenWidth: UInt32, screenHeight: UInt32, cellWidth: UInt32, cellHeight: UInt32) {
        self.screenWidth = screenWidth
        self.screenHeight = screenHeight
        self.cellWidth = cellWidth
        self.cellHeight = cellHeight
    }
}
