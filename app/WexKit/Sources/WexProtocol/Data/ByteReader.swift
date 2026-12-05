/// Little-endian reader over a frame payload.
struct ByteReader {
    private let bytes: [UInt8]
    private var index: Int
    private let kind: UInt8

    init(_ bytes: [UInt8], from index: Int, kind: UInt8) {
        self.bytes = bytes
        self.index = index
        self.kind = kind
    }

    mutating func integer<T: FixedWidthInteger>(_: T.Type) throws(FrameError) -> T {
        let size = MemoryLayout<T>.size
        guard index + size <= bytes.count else { throw .truncated(kind: kind) }
        var value: T = 0
        for i in 0..<size {
            value |= T(truncatingIfNeeded: bytes[index + i]) << (8 * i)
        }
        index += size
        return value
    }

    mutating func rest() -> [UInt8] {
        defer { index = bytes.count }
        return Array(bytes[index...])
    }
}
