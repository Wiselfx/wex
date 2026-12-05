/// First byte of every data-channel frame.
public enum FrameKind {
    public static let snapshotBegin: UInt8 = 0x01
    public static let snapshotChunk: UInt8 = 0x02
    public static let snapshotEnd: UInt8 = 0x03
    public static let output: UInt8 = 0x04
    public static let size: UInt8 = 0x05
    public static let exited: UInt8 = 0x06
    public static let input: UInt8 = 0x81
    public static let resize: UInt8 = 0x82
    public static let resync: UInt8 = 0x83
}
