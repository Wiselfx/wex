import WexProtocol

/// What the terminal screen's More menu asks for.
enum TerminalMenuAction {
    case splitRight
    case splitDown
    case closePane
    case newWindow
    case renameWindow
    case moveWindow(by: Int)
    case markUnread
    case closeWindow
    case renameTerminal
    case closeTerminal
    case compose
    case insertPhoto
    case insertFile
    case find
    case openPort(UInt16)
    case showKeyboard
    case settings
    case renameSession
    case closeSession
}
