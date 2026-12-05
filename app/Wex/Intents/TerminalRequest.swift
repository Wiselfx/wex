import Foundation

/// A terminal to open from a shortcut: on a saved host, optionally in a folder, optionally
/// with a command typed into its shell.
struct TerminalRequest: Identifiable, Hashable {
    let id = UUID()
    let host: UUID
    var folder: String?
    var command: String?
}
