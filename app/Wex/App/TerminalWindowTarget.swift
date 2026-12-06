import Foundation

/// What a terminal window opened with Open in New Window shows: a block on a saved server.
/// Codable, so the system can restore the window.
struct TerminalWindowTarget: Codable, Hashable {
    var host: UUID
    var block: String
}
