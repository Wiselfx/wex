import Foundation
import Observation
import WexProtocol

/// Which program reports the user has seen. A report is a block's status since a time (the
/// server's `since`); it is seen once its block is on screen while it holds. Waiting,
/// failed and done reports not yet seen need attention: they count toward the badge and
/// show a dot. A block marked unread needs attention until it is shown again.
///
/// Each report notifies at most once (``claimAlert(_:)``). A muted block never needs
/// attention and never notifies; its status still shows.
///
/// One entry per block, holding only its latest report, so a long-held report is never
/// pushed out by other blocks' activity. Kept in user defaults; a block untouched for
/// ``retention`` (closed long ago) is dropped at launch.
@MainActor
@Observable
final class ActivityLedger {
    static let shared = ActivityLedger()
    static let retention: TimeInterval = 30 * 24 * 60 * 60

    private(set) var entries: [String: ActivityLedgerEntry]
    private static let key = "activity.ledger"

    private init() {
        let stored = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([String: ActivityLedgerEntry].self, from: $0) }
        let cutoff = Date.now.addingTimeInterval(-Self.retention)
        entries = (stored ?? Self.migrated()).filter { $0.value.touched > cutoff }
    }

    /// Whether the block's current report may notify: true once per report, so a reconnect
    /// or relaunch that reports the same status again stays quiet. Reports without a start
    /// time (older servers) always may.
    func claimAlert(_ block: BlockInfo) -> Bool {
        var entry = entry(block)
        defer { store(entry, for: block) }
        guard !entry.muted else { return false }
        guard let receipt = Self.receipt(block) else { return true }
        guard entry.alerted != receipt, entry.seen != receipt else { return false }
        entry.alerted = receipt
        return true
    }

    /// The block's current report waits, failed or finished, unseen; or the block is
    /// marked unread.
    func needsAttention(_ block: BlockInfo) -> Bool {
        let entry = entries[block.id.description]
        guard entry?.muted != true else { return false }
        if entry?.unread == true { return true }
        guard let state = block.activity.state, state != .working, let kind = AlertKind(state), kind.showsInList,
              let receipt = Self.receipt(block)
        else { return false }
        return entry?.seen != receipt
    }

    /// The block is on screen: its report is seen and an unread mark goes.
    func markSeen(_ block: BlockInfo) {
        var entry = entry(block)
        let receipt = Self.receipt(block)
        guard entry.unread || receipt != nil && entry.seen != receipt else { return }
        entry.unread = false
        if let receipt { entry.seen = receipt }
        store(entry, for: block)
    }

    func isMuted(_ block: BlockInfo) -> Bool {
        entries[block.id.description]?.muted == true
    }

    func setMuted(_ block: BlockInfo, _ value: Bool) {
        var entry = entry(block)
        entry.muted = value
        store(entry, for: block)
    }

    func markUnread(_ block: BlockInfo) {
        var entry = entry(block)
        entry.unread = true
        store(entry, for: block)
    }

    func markAllSeen(_ blocks: [BlockInfo]) {
        for block in blocks { markSeen(block) }
    }

    private func entry(_ block: BlockInfo) -> ActivityLedgerEntry {
        entries[block.id.description] ?? ActivityLedgerEntry()
    }

    private func store(_ entry: ActivityLedgerEntry, for block: BlockInfo) {
        var entry = entry
        entry.touched = .now
        entries[block.id.description] = entry
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    private static func receipt(_ block: BlockInfo) -> String? {
        guard let since = block.activity.since, let state = block.activity.state else { return nil }
        return "\(since)@\(state.rawValue)"
    }

    /// Entries from the earlier lists of receipts (`block@since@state`) and block sets.
    private static func migrated() -> [String: ActivityLedgerEntry] {
        let defaults = UserDefaults.standard
        var entries: [String: ActivityLedgerEntry] = [:]
        func receipts(_ key: String, _ apply: (inout ActivityLedgerEntry, String) -> Void) {
            for old in defaults.stringArray(forKey: key) ?? [] {
                guard let at = old.firstIndex(of: "@") else { continue }
                apply(&entries[String(old[..<at]), default: ActivityLedgerEntry()], String(old[old.index(after: at)...]))
            }
        }
        receipts("activity.seen") { $0.seen = $1 }
        receipts("activity.alerted") { $0.alerted = $1 }
        for id in defaults.stringArray(forKey: "activity.unread") ?? [] { entries[id, default: ActivityLedgerEntry()].unread = true }
        for id in defaults.stringArray(forKey: "activity.muted") ?? [] { entries[id, default: ActivityLedgerEntry()].muted = true }
        for key in ["activity.seen", "activity.alerted", "activity.unread", "activity.muted"] { defaults.removeObject(forKey: key) }
        return entries
    }
}
