/// Where the viewport sits in the scrollable area (history plus screen), in rows.
public struct TerminalScrollbar: Hashable, Sendable {
    public var total: UInt64
    public var offset: UInt64
    public var length: UInt64

    /// Following live output (not scrolled back).
    public var isAtBottom: Bool { offset + length >= total }
}
