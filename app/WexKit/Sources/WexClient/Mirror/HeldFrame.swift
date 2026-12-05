/// Live data that arrived before the snapshot it follows became usable.
enum HeldFrame {
    case output(offset: UInt64, bytes: [UInt8])
    case size(offset: UInt64, cols: UInt16, rows: UInt16)
}
