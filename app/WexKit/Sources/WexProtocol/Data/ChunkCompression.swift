/// How `snapshotChunk` payloads are encoded.
public enum ChunkCompression: UInt8, Hashable, Sendable {
    case none = 0
    /// Raw DEFLATE (RFC 1951), each chunk compressed independently.
    case deflate = 1
}
