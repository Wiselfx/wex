public struct NewSplit: Hashable, Sendable, Encodable {
    public var session: SessionID
    /// The block or split whose space to divide. Nil: the focused block of `window`, or of
    /// the active window.
    public var anchor: String?
    public var window: WindowID?
    public var direction: SplitDirection
    public var side: SplitSide
    public var ratio: Double?
    public var layout: LayoutInput
    /// Focus the first new block and make its window active.
    public var focus: Bool
    public var size: GridSize?

    public init(
        session: SessionID, anchor: BlockID? = nil, window: WindowID? = nil, direction: SplitDirection,
        side: SplitSide = .after, ratio: Double? = nil, layout: LayoutInput = .shell, focus: Bool = false,
        size: GridSize? = nil, idempotencyKey: String? = nil
    ) {
        self.idempotencyKey = idempotencyKey
        self.session = session
        self.anchor = anchor?.rawValue
        self.window = window
        self.direction = direction
        self.side = side
        self.ratio = ratio
        self.layout = layout
        self.focus = focus
        self.size = size
    }

    /// The same key on a retry returns the first call's response instead of creating again.
    public var idempotencyKey: String?

    enum CodingKeys: String, CodingKey {
        case session, anchor, window, direction, side, ratio, layout, focus, size
        case idempotencyKey = "idempotency_key"
    }
}
