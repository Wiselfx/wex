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
    /// Sessions, windows and split layouts; see `docs/protocol.md`.
    case sessionList
    case sessionCreate(SessionCreate)
    case sessionDestroy(SessionRef)
    case sessionView(SessionRef)
    case sessionSetLabel(SessionSetLabel)
    case sessionNewWindow(NewWindow)
    case sessionNewSplit(NewSplit)
    case sessionCloseWindow(WindowRef)
    case sessionSetWindowLabel(WindowSetLabel)
    case sessionMoveWindow(MoveWindow)
    case sessionFocusWindow(WindowRef)
    case sessionFocusBlock(SessionBlockRef)
    case sessionFocusDirection(FocusDirectionParams)
    case sessionFocusNextPane(FocusStep)
    case sessionFocusPreviousPane(FocusStep)
    case sessionFocusNextWindow(FocusStep)
    case sessionFocusPreviousWindow(FocusStep)
    case sessionZoomBlock(ZoomBlock)
    case sessionResizePane(ResizePane)
    case sessionBalanceWindow(BalanceWindow)
    case sessionSwapBlocks(SwapBlocks)
    case sessionMoveBlock(MoveBlock)
    case sessionDetachBlock(SessionBlockRef)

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
        case .sessionList: "session.list"
        case .sessionCreate: "session.create"
        case .sessionDestroy: "session.destroy"
        case .sessionView: "session.view"
        case .sessionSetLabel: "session.set_label"
        case .sessionNewWindow: "session.new_window"
        case .sessionNewSplit: "session.new_split"
        case .sessionCloseWindow: "session.close_window"
        case .sessionSetWindowLabel: "session.set_window_label"
        case .sessionMoveWindow: "session.move_window"
        case .sessionFocusWindow: "session.focus_window"
        case .sessionFocusBlock: "session.focus_block"
        case .sessionFocusDirection: "session.focus_direction"
        case .sessionFocusNextPane: "session.focus_next_pane"
        case .sessionFocusPreviousPane: "session.focus_previous_pane"
        case .sessionFocusNextWindow: "session.focus_next_window"
        case .sessionFocusPreviousWindow: "session.focus_previous_window"
        case .sessionZoomBlock: "session.zoom_block"
        case .sessionResizePane: "session.resize_pane"
        case .sessionBalanceWindow: "session.balance_window"
        case .sessionSwapBlocks: "session.swap_blocks"
        case .sessionMoveBlock: "session.move_block"
        case .sessionDetachBlock: "session.detach_block"
        }
    }
}
