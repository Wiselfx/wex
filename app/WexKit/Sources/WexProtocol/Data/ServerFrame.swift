/// Server → client data-channel frame.
///
/// Output frames carry the stream offset of their first byte, so a client can verify it saw
/// an unbroken stream since its snapshot and ask for ``ClientFrame/resync`` otherwise.
public enum ServerFrame: Hashable, Sendable {
    case snapshotBegin(offset: UInt64, length: UInt64, compression: ChunkCompression)
    /// Decompresses to whole snapshot records; the first one ends at READY.
    case snapshotChunk([UInt8])
    case snapshotEnd
    case output(offset: UInt64, bytes: [UInt8])
    /// The terminal was resized at `offset`; apply before later output.
    case size(offset: UInt64, cols: UInt16, rows: UInt16)
    case exited(code: Int32)

    public init(decoding frame: [UInt8]) throws(FrameError) {
        guard let kind = frame.first else { throw .empty }
        var r = ByteReader(frame, from: 1, kind: kind)
        switch kind {
        case FrameKind.snapshotBegin:
            let offset = try r.integer(UInt64.self)
            let length = try r.integer(UInt64.self)
            let raw = try r.integer(UInt8.self)
            guard let compression = ChunkCompression(rawValue: raw) else { throw .unknownCompression(raw) }
            self = .snapshotBegin(offset: offset, length: length, compression: compression)
        case FrameKind.snapshotChunk:
            self = .snapshotChunk(r.rest())
        case FrameKind.snapshotEnd:
            self = .snapshotEnd
        case FrameKind.output:
            let offset = try r.integer(UInt64.self)
            self = .output(offset: offset, bytes: r.rest())
        case FrameKind.size:
            let offset = try r.integer(UInt64.self)
            let cols = try r.integer(UInt16.self)
            let rows = try r.integer(UInt16.self)
            self = .size(offset: offset, cols: cols, rows: rows)
        case FrameKind.exited:
            self = .exited(code: Int32(bitPattern: try r.integer(UInt32.self)))
        default:
            throw .unknownKind(kind)
        }
    }

    public var encoded: [UInt8] {
        switch self {
        case .snapshotBegin(let offset, let length, let compression):
            var w = ByteWriter(kind: FrameKind.snapshotBegin, capacity: 18)
            w.append(offset)
            w.append(length)
            w.append(compression.rawValue)
            return w.bytes
        case .snapshotChunk(let bytes):
            var w = ByteWriter(kind: FrameKind.snapshotChunk, capacity: bytes.count + 1)
            w.append(contentsOf: bytes)
            return w.bytes
        case .snapshotEnd:
            return [FrameKind.snapshotEnd]
        case .output(let offset, let bytes):
            var w = ByteWriter(kind: FrameKind.output, capacity: bytes.count + 9)
            w.append(offset)
            w.append(contentsOf: bytes)
            return w.bytes
        case .size(let offset, let cols, let rows):
            var w = ByteWriter(kind: FrameKind.size, capacity: 13)
            w.append(offset)
            w.append(cols)
            w.append(rows)
            return w.bytes
        case .exited(let code):
            var w = ByteWriter(kind: FrameKind.exited, capacity: 5)
            w.append(UInt32(bitPattern: code))
            return w.bytes
        }
    }
}
