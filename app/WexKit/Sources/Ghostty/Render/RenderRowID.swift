/// A row's identity across render-state updates. A row with the same id that isn't dirty
/// has the same content as last frame, so its prepared glyphs can be reused.
public struct RenderRowID: Hashable, Sendable {
    public var high: UInt64
    public var low: UInt64
}
