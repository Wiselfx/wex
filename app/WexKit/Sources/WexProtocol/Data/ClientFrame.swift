/// Client → server data-channel frame.
public enum ClientFrame: Hashable, Sendable {
    /// Bytes for the PTY, already encoded by libghostty's key, mouse or paste encoder.
    case input([UInt8])
    case resize(cols: UInt16, rows: UInt16, cellWidthPx: UInt32, cellHeightPx: UInt32)
    /// Discard the stream and send a fresh snapshot.
    case resync

    public init(decoding frame: [UInt8]) throws(FrameError) {
        guard let kind = frame.first else { throw .empty }
        var r = ByteReader(frame, from: 1, kind: kind)
        switch kind {
        case FrameKind.input:
            self = .input(r.rest())
        case FrameKind.resize:
            let cols = try r.integer(UInt16.self)
            let rows = try r.integer(UInt16.self)
            let width = try r.integer(UInt32.self)
            let height = try r.integer(UInt32.self)
            self = .resize(cols: cols, rows: rows, cellWidthPx: width, cellHeightPx: height)
        case FrameKind.resync:
            self = .resync
        default:
            throw .unknownKind(kind)
        }
    }

    public var encoded: [UInt8] {
        switch self {
        case .input(let bytes):
            var w = ByteWriter(kind: FrameKind.input, capacity: bytes.count + 1)
            w.append(contentsOf: bytes)
            return w.bytes
        case .resize(let cols, let rows, let width, let height):
            var w = ByteWriter(kind: FrameKind.resize, capacity: 13)
            w.append(cols)
            w.append(rows)
            w.append(width)
            w.append(height)
            return w.bytes
        case .resync:
            return [FrameKind.resync]
        }
    }
}
