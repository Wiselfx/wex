/// What changed after applying frames, so the UI redraws only what it must.
public struct BlockMirrorChanges: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    /// ``BlockMirror/terminal`` is a new object (first attach or resync): rebind the renderer.
    public static let terminalReplaced = BlockMirrorChanges(rawValue: 1 << 0)
    /// Cells, cursor or history changed.
    public static let content = BlockMirrorChanges(rawValue: 1 << 1)
    /// Columns or rows changed.
    public static let size = BlockMirrorChanges(rawValue: 1 << 2)
    /// The program exited.
    public static let exited = BlockMirrorChanges(rawValue: 1 << 3)
    /// The width changed while history was still being restored, so the rest of it can't
    /// be applied. The screen stays live and correct; send `Resync` to get full history.
    public static let resyncNeeded = BlockMirrorChanges(rawValue: 1 << 4)
}
