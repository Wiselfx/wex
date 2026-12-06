/// A session's windows and layouts. `revision` rises with every change; keep the view
/// with the highest.
public struct SessionView: Hashable, Sendable, Decodable, Identifiable {
    public var id: SessionID
    public var label: String
    public var revision: UInt64
    public var activeWindow: WindowID?
    public var windows: [WindowView]

    /// The window holding `block`.
    public func window(of block: BlockID) -> WindowView? {
        windows.first { $0.layout.blocks.contains(block) }
    }

    enum CodingKeys: String, CodingKey {
        case id, label, revision, windows
        case activeWindow = "active_window"
    }
}
