/// How to move a terminal's viewport through its history.
public enum ViewportScroll: Hashable, Sendable {
    case top
    /// Back to live output.
    case bottom
    /// Negative scrolls back into history, positive toward live output.
    case rows(Int)
    /// An absolute row in the scrollable area (``TerminalScrollbar/offset`` space).
    case row(UInt64)
    /// Jump by shell prompts (needs semantic prompt marks from the shell).
    case prompts(Int)
}
