/// What a layout node holds.
public indirect enum LayoutContent: Hashable, Sendable {
    case block(BlockID)
    case split(LayoutSplit)
}
