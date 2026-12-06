public struct NewWindow: Hashable, Sendable, Encodable {
    public var session: SessionID
    public var label: String?
    public var layout: LayoutInput
    /// Make it the active window; nil: yes.
    public var focus: Bool?
    public var size: GridSize?

    public init(
        session: SessionID, label: String? = nil, layout: LayoutInput = .shell, focus: Bool? = nil,
        size: GridSize? = nil, idempotencyKey: String? = nil
    ) {
        self.idempotencyKey = idempotencyKey
        self.session = session
        self.label = label
        self.layout = layout
        self.focus = focus
        self.size = size
    }

    /// The same key on a retry returns the first call's response instead of creating again.
    public var idempotencyKey: String?

    enum CodingKeys: String, CodingKey {
        case session, label, layout, focus, size
        case idempotencyKey = "idempotency_key"
    }
}
