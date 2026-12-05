enum TerminalStatus: Equatable {
    case attaching
    case live
    case exited(Int32)
    case failed(String)
}
