public struct WindowView: Hashable, Sendable, Decodable, Identifiable {
    public var id: WindowID
    public var label: String
    public var isActive: Bool
    /// Receives typing; every window has one.
    public var focusedBlock: BlockID
    /// Fills the window while set; the layout is unchanged underneath.
    public var zoomedBlock: BlockID?
    public var layout: LayoutNode

    enum CodingKeys: String, CodingKey {
        case id, label, layout
        case isActive = "is_active"
        case focusedBlock = "focused_block"
        case zoomedBlock = "zoomed_block"
    }
}
