public struct ZoomBlock: Hashable, Sendable, Encodable {
    public var session: SessionID
    /// Focused and its window made active. Nil: the focused block of `window`, or of the
    /// active window.
    public var block: BlockID?
    public var window: WindowID?
    /// Nil: switch.
    public var zoom: Bool?

    public init(session: SessionID, block: BlockID? = nil, window: WindowID? = nil, zoom: Bool? = nil) {
        self.session = session
        self.block = block
        self.window = window
        self.zoom = zoom
    }
}
