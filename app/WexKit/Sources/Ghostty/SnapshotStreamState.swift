public enum SnapshotStreamState: Equatable, Sendable {
    /// The renderable head (through READY) hasn't fully arrived.
    case waitingForHead
    /// The terminal can be shown and fed live output; older history is still arriving.
    case restoringHistory
    /// Everything, including all history, is restored.
    case complete
}
