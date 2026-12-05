public struct BlockClose: Hashable, Sendable, Codable {
    public var block: BlockID
    /// Hold the block, running but unlisted, this long (600 at most) so `block.undo_close`
    /// can reopen it. Nil or 0: close now.
    public var undoableForSecs: UInt32?

    public init(block: BlockID, undoableForSecs: UInt32? = nil) {
        self.block = block
        self.undoableForSecs = undoableForSecs
    }

    enum CodingKeys: String, CodingKey {
        case block
        case undoableForSecs = "undoable_for_secs"
    }
}
