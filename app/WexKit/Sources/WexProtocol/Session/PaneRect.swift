/// A block's place in its window.
public struct PaneRect: Hashable, Sendable, Identifiable {
    public var block: BlockID
    public var rect: LayoutRect

    public var id: BlockID { block }

    public init(block: BlockID, rect: LayoutRect) {
        self.block = block
        self.rect = rect
    }
}
