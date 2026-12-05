/// Little-endian frame builder.
struct ByteWriter {
    private(set) var bytes: [UInt8]

    init(kind: UInt8, capacity: Int = 16) {
        bytes = [kind]
        bytes.reserveCapacity(capacity)
    }

    mutating func append<T: FixedWidthInteger>(_ value: T) {
        withUnsafeBytes(of: value.littleEndian) { bytes.append(contentsOf: $0) }
    }

    mutating func append(contentsOf other: [UInt8]) {
        bytes.append(contentsOf: other)
    }
}
