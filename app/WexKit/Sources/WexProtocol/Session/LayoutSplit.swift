public struct LayoutSplit: Hashable, Sendable, Decodable {
    public var id: SplitID
    public var direction: SplitDirection
    /// The `before` part's share.
    public var ratio: Double
    public var before: LayoutNode
    public var after: LayoutNode

    public init(id: SplitID, direction: SplitDirection, ratio: Double, before: LayoutNode, after: LayoutNode) {
        self.id = id
        self.direction = direction
        self.ratio = ratio
        self.before = before
        self.after = after
    }
}
