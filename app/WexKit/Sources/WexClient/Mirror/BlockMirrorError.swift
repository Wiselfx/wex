import Ghostty
import WexProtocol

/// The stream can't be applied; the client should send `Resync` and start over.
public enum BlockMirrorError: Error, Equatable, Sendable {
    case outOfOrder(String)
    case gap(expected: UInt64, got: UInt64)
    case decompression(code: Int32)
    case framing(SnapshotFramingError)
    case ghostty(GhosttyError)
}
