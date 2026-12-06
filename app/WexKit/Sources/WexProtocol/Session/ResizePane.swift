/// Sets the ratio of the innermost split in `direction` between two blocks.
public struct ResizePane: Hashable, Sendable, Encodable {
    public var session: SessionID
    public var direction: SplitDirection
    public var beforeBlock: BlockID
    public var afterBlock: BlockID
    public var ratio: Double

    public init(session: SessionID, direction: SplitDirection, beforeBlock: BlockID, afterBlock: BlockID, ratio: Double) {
        self.session = session
        self.direction = direction
        self.beforeBlock = beforeBlock
        self.afterBlock = afterBlock
        self.ratio = ratio
    }

    enum CodingKeys: String, CodingKey {
        case session, direction, ratio
        case beforeBlock = "before_block"
        case afterBlock = "after_block"
    }
}
