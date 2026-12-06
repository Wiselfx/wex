/// Places `block`, from any window or detached, beside `anchor`.
public struct MoveBlock: Hashable, Sendable, Encodable {
    public var session: SessionID
    public var block: BlockID
    public var anchor: BlockID
    public var direction: SplitDirection
    public var side: SplitSide
    public var ratio: Double?

    public init(session: SessionID, block: BlockID, anchor: BlockID, direction: SplitDirection, side: SplitSide = .after, ratio: Double? = nil) {
        self.session = session
        self.block = block
        self.anchor = anchor
        self.direction = direction
        self.side = side
        self.ratio = ratio
    }
}
