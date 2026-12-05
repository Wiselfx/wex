/// Protocol constants shared with the server (`wex-protocol` crate).
public enum Wire {
    /// Protocol revision this client speaks; sent in `hello`.
    public static let apiRevision: UInt32 = 1
    /// libghostty-vt snapshot format this build decodes (same pinned Ghostty as the server).
    public static let snapshotFormat: UInt16 = 1
    public static let controlSubprotocol = "wex.control.v1"
    public static let dataSubprotocol = "wex.data.v1"
    public static let controlPath = "/api/control"
    public static let dataPath = "/api/data"
}
