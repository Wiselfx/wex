public struct NewWindow: Hashable, Sendable, Encodable {
    public var session: SessionID
    public var label: String?
    public var layout: LayoutInput
    /// Make it the active window; nil: yes.
    public var focus: Bool?
    public var size: GridSize?

    public init(session: SessionID, label: String? = nil, layout: LayoutInput = .shell, focus: Bool? = nil, size: GridSize? = nil) {
        self.session = session
        self.label = label
        self.layout = layout
        self.focus = focus
        self.size = size
    }
}
