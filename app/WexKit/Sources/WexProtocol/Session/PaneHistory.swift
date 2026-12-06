/// The panes shown, in order, for going back and forward across windows and sessions. A
/// newly shown pane drops the forward entries; closed panes are skipped.
public struct PaneHistory: Hashable, Sendable {
    public private(set) var entries: [BlockID] = []
    public private(set) var index = -1
    public static let limit = 50

    public init() {}

    /// `block` is now shown. Showing the current entry again (as after ``back(_:)``) is no
    /// visit.
    public mutating func visit(_ block: BlockID) {
        if entries.indices.contains(index), entries[index] == block { return }
        entries.removeSubrange((index + 1)...)
        entries.removeAll { $0 == block }
        entries.append(block)
        if entries.count > Self.limit { entries.removeFirst(entries.count - Self.limit) }
        index = entries.count - 1
    }

    /// The nearest earlier pane that still exists, made current.
    public mutating func back(_ exists: (BlockID) -> Bool) -> BlockID? {
        step(-1, exists)
    }

    /// The nearest later pane that still exists, made current.
    public mutating func forward(_ exists: (BlockID) -> Bool) -> BlockID? {
        step(1, exists)
    }

    private mutating func step(_ delta: Int, _ exists: (BlockID) -> Bool) -> BlockID? {
        var i = index + delta
        while entries.indices.contains(i) {
            if exists(entries[i]) {
                index = i
                return entries[i]
            }
            i += delta
        }
        return nil
    }
}
