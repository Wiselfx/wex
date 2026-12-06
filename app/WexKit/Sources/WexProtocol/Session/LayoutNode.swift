/// One node of a window's layout: a block, or a split of two nodes.
public struct LayoutNode: Hashable, Sendable, Decodable {
    public var rect: LayoutRect
    public var content: LayoutContent

    public init(rect: LayoutRect, content: LayoutContent) {
        self.rect = rect
        self.content = content
    }

    /// Blocks in layout order: each split's `before` part first.
    public var blocks: [BlockID] {
        switch content {
        case .block(let id): [id]
        case .split(let split): split.before.blocks + split.after.blocks
        }
    }

    /// Each block's rectangle.
    public var blockRects: [PaneRect] {
        switch content {
        case .block(let id): [PaneRect(block: id, rect: rect)]
        case .split(let split): split.before.blockRects + split.after.blockRects
        }
    }

    enum CodingKeys: String, CodingKey {
        case rect, block, split
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rect = try c.decode(LayoutRect.self, forKey: .rect)
        if let block = try c.decodeIfPresent(BlockID.self, forKey: .block) {
            content = .block(block)
        } else {
            content = .split(try c.decode(LayoutSplit.self, forKey: .split))
        }
    }
}
