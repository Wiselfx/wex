import WexProtocol

/// One row of a card of tabs: a window and the block it shows (its focused pane), or a block
/// in no window.
struct TabEntry: Identifiable {
    let block: BlockInfo
    /// The window the row stands for; nil for a block in no window.
    let window: WindowView?
    /// The panes of the window; 1 for a block in no window.
    let panes: Int

    /// The window's id, else the block's: stable while the row stays.
    var id: String { window?.id.rawValue ?? block.id.rawValue }
}
