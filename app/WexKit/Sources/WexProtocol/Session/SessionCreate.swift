public struct SessionCreate: Hashable, Sendable, Encodable {
    /// Nil: two words the server picks.
    public var label: String?
    /// The first window's layout; nil: no windows.
    public var layout: LayoutInput?
    /// Size of each new block until a client resizes it.
    public var size: GridSize?

    public init(label: String? = nil, layout: LayoutInput? = nil, size: GridSize? = nil) {
        self.label = label
        self.layout = layout
        self.size = size
    }
}
