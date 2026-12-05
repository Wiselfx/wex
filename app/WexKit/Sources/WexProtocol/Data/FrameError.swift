public enum FrameError: Error, Hashable, Sendable {
    case empty
    case unknownKind(UInt8)
    case truncated(kind: UInt8)
    case unknownCompression(UInt8)
}
