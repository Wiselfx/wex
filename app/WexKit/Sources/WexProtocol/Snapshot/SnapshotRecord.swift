public struct SnapshotRecord: Hashable, Sendable {
    public let tag: UInt16
    /// Offset of the record header in the snapshot.
    public let start: Int
    /// Offset just past the payload.
    public let end: Int
}
