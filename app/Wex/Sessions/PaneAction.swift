import WexProtocol

/// What a pane's header, menu or drop asks of the screen.
enum PaneAction {
    case focus(BlockID)
    case split(BlockID, SplitDirection)
    /// Fills the window with the pane, or restores the layout.
    case toggleZoom(BlockID)
    case detach(BlockID)
    case close(BlockID)
    /// A pane dragged onto another: swap places, or move beside it.
    case drop(BlockID, onto: BlockID, PaneDropZone)
}
