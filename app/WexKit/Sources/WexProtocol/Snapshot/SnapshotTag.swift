/// libghostty-vt snapshot record tags (Ghostty `src/terminal/snapshot/record.zig`).
public enum SnapshotTag {
    public static let terminal: UInt16 = 1
    public static let screen: UInt16 = 2
    public static let page: UInt16 = 3
    public static let history: UInt16 = 4
    public static let ready: UInt16 = 5
    public static let finish: UInt16 = 6
    public static let continuation: UInt16 = 7
    public static let kittyImageStorage: UInt16 = 8
    public static let kittyImagePayload: UInt16 = 9
    public static let kittyImagePagePlacements: UInt16 = 10
}
