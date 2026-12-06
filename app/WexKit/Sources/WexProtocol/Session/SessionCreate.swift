public struct SessionCreate: Hashable, Sendable, Encodable {
    /// Nil: two words the server picks.
    public var label: String?
    /// The first window's layout; nil: no windows.
    public var layout: LayoutInput?
    /// Size of each new block until a client resizes it.
    public var size: GridSize?

    public init(label: String? = nil, layout: LayoutInput? = nil, size: GridSize? = nil, idempotencyKey: String? = nil) {
        self.idempotencyKey = idempotencyKey
        self.label = label
        self.layout = layout
        self.size = size
    }

    /// The same key on a retry returns the first call's response instead of creating again.
    public var idempotencyKey: String?

    enum CodingKeys: String, CodingKey {
        case label, layout, size
        case idempotencyKey = "idempotency_key"
    }
}
