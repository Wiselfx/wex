import WexProtocol

/// Window and pane keys of the terminal view, run by the screen.
enum LayoutCommand {
    /// ⌘D: a shell to the right of the shown pane.
    case splitRight
    /// ⌘⇧D: a shell below the shown pane.
    case splitDown
    /// ⌘T: a window in the shown pane's session; a terminal for a detached block.
    case newWindow
    /// ⌘⇧[: the previous window; the previous terminal for a detached block.
    case previousWindow
    /// ⌘⇧]: the next window; the next terminal for a detached block.
    case nextWindow
    /// ⌘⌥ arrow: the pane in that direction.
    case focus(FocusDirection)
    /// ⌘⇧↩: the shown pane fills its window, or the layout returns.
    case toggleZoom
    /// ⌘⌥[: the pane shown before, in any window or session.
    case back
    /// ⌘⌥]: the pane shown after, once gone back.
    case forward
}
