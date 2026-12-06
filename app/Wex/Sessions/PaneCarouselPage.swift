import WexProtocol

/// A page of a ``PaneCarousel``: a pane, or the page after the last that adds one.
enum PaneCarouselPage: Hashable {
    case pane(BlockID)
    case newPane
}
