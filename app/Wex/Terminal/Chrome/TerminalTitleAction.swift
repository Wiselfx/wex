import WexProtocol

/// What the terminal screen's title menu asks for.
enum TerminalTitleAction {
    case show(BlockID)
    case newWindow
    case overview
}
