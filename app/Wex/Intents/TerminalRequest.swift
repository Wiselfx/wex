import Foundation
import WexProtocol

/// A terminal to open from a shortcut or a notification: an existing block, or a new one
/// on a saved host, optionally in a folder, optionally with a command typed into its shell.
struct TerminalRequest: Identifiable, Hashable {
    let id = UUID()
    let createdAt = Date.now
    let host: UUID
    var folder: String?
    var command: String?
    /// Show this block instead of starting one.
    var block: BlockID?
}
