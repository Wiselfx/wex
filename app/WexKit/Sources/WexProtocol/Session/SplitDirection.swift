public enum SplitDirection: String, Hashable, Sendable, Codable, CaseIterable {
    /// `before` on the left, `after` on the right.
    case horizontal
    /// `before` on top, `after` below.
    case vertical
}
