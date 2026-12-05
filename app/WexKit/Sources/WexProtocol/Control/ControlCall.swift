/// A control-channel method and its parameters.
public enum ControlCall: Hashable, Sendable {
    case hello(Hello)
    case blockList
    case blockGet(BlockRef)
    case blockCreate(BlockCreate)
    case blockClose(BlockClose)
    /// Reopens the block closed most recently with `undoableForSecs`; returns its ``BlockInfo``.
    case blockUndoClose
    /// Returns a one-time ticket for the block's data socket.
    case blockAttach(BlockAttach)
    /// Sets the block's name; an empty name removes it.
    case blockRename(BlockRename)
    /// Reserves a file upload; see ``UploadResult``.
    case blockUpload(BlockUpload)
    case blockDownload(BlockDownload)
    /// Types text into the block.
    case blockWrite(BlockWrite)

    public var method: String {
        switch self {
        case .hello: "hello"
        case .blockList: "block.list"
        case .blockGet: "block.get"
        case .blockCreate: "block.create"
        case .blockClose: "block.close"
        case .blockUndoClose: "block.undo_close"
        case .blockAttach: "block.attach"
        case .blockRename: "block.rename"
        case .blockUpload: "block.upload"
        case .blockDownload: "block.download"
        case .blockWrite: "block.write"
        }
    }
}
