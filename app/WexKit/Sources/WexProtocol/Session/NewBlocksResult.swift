/// Blocks a new window or split started, in layout order.
public struct NewBlocksResult: Hashable, Sendable, Decodable {
    public var window: WindowID
    public var blocks: [BlockID]
}
