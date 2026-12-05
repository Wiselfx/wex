/// Actions on the terminal view that the toolbar (and keys) can run.
enum TerminalAction {
    case previousPrompt
    case nextPrompt
    case pageUp
    case pageDown
    case top
    case bottom
    /// The find navigator.
    case find
}
