import Ghostty
import WexProtocol

/// A snapshot being received and restored.
final class IncomingSnapshot {
    let offset: UInt64
    let compression: ChunkCompression
    let stream: SnapshotStream
    var held: [HeldFrame] = []
    var ended = false
    /// History can no longer be applied (the width changed); remaining chunks are ignored
    /// until the resync's new snapshot begins.
    var abandoned = false
    /// Everything is restored, possibly before `snapshotEnd` arrived.
    var restored = false

    init(offset: UInt64, compression: ChunkCompression) throws(GhosttyError) {
        self.offset = offset
        self.compression = compression
        self.stream = try SnapshotStream()
    }

    var isReady: Bool { stream.terminal != nil }
}
