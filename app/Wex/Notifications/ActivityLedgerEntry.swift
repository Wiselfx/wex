import Foundation

/// What the user has seen of one block: its latest report seen and notified (each
/// `since@state`), an unread mark, a mute, and when the entry last changed.
struct ActivityLedgerEntry: Codable, Equatable {
    var seen: String?
    var alerted: String?
    var unread = false
    var muted = false
    var touched = Date.now
}
