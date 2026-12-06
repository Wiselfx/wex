/// Blocks to create and how to arrange them: `{"block": {...}}` or `{"split": {...}}`.
public indirect enum LayoutInput: Hashable, Sendable, Encodable {
    case block(BlockSpec)
    case split(direction: SplitDirection, ratio: Double? = nil, before: LayoutInput, after: LayoutInput)

    /// One login shell.
    public static let shell = LayoutInput.block(BlockSpec())

    enum CodingKeys: String, CodingKey {
        case block, split
    }

    enum SplitKeys: String, CodingKey {
        case direction, ratio, before, after
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .block(let spec):
            try c.encode(spec, forKey: .block)
        case .split(let direction, let ratio, let before, let after):
            var s = c.nestedContainer(keyedBy: SplitKeys.self, forKey: .split)
            try s.encode(direction, forKey: .direction)
            try s.encodeIfPresent(ratio, forKey: .ratio)
            try s.encode(before, forKey: .before)
            try s.encode(after, forKey: .after)
        }
    }
}
