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
/// Kept in user defaults, so attention survives relaunch; the oldest receipts are dropped
/// beyond a few hundred.
@MainActor
@Observable
final class ActivityLedger {
    static let shared = ActivityLedger()

    private(set) var seen: [String]
    private(set) var unread: Set<String>
    private(set) var muted: Set<String>
    @ObservationIgnored private var alerted: [String]
    private static let seenKey = "activity.seen"
    private static let alertedKey = "activity.alerted"
    private static let unreadKey = "activity.unread"
    private static let mutedKey = "activity.muted"
    private static let seenLimit = 400

    private init() {
        seen = UserDefaults.standard.stringArray(forKey: Self.seenKey) ?? []
        unread = Set(UserDefaults.standard.stringArray(forKey: Self.unreadKey) ?? [])
        muted = Set(UserDefaults.standard.stringArray(forKey: Self.mutedKey) ?? [])
        alerted = UserDefaults.standard.stringArray(forKey: Self.alertedKey) ?? []
    }

    /// Whether the block's current report may notify: true once per report, so a reconnect
    /// or relaunch that reports the same status again stays quiet. Reports without a start
    /// time (older servers) always may.
    func claimAlert(_ block: BlockInfo) -> Bool {
        guard !isMuted(block) else { return false }
        guard let receipt = Self.receipt(block) else { return true }
        guard !alerted.contains(receipt), !seen.contains(receipt) else { return false }
        alerted.append(receipt)
        if alerted.count > Self.seenLimit { alerted.removeFirst(alerted.count - Self.seenLimit) }
        UserDefaults.standard.set(alerted, forKey: Self.alertedKey)
        return true
    }

    /// The block's current report waits, failed or finished, unseen; or the block is
    /// marked unread.
    func needsAttention(_ block: BlockInfo) -> Bool {
        guard !isMuted(block) else { return false }
        if unread.contains(block.id.description) { return true }
        guard let state = block.activity.state, state != .working, let kind = AlertKind(state), kind.showsInList,
              let receipt = Self.receipt(block)
        else { return false }
        return !seen.contains(receipt)
    }

    /// The block is on screen: its report is seen and an unread mark goes.
    func markSeen(_ block: BlockInfo) {
        var changed = unread.remove(block.id.description) != nil
        if let receipt = Self.receipt(block), !seen.contains(receipt) {
            seen.append(receipt)
            if seen.count > Self.seenLimit { seen.removeFirst(seen.count - Self.seenLimit) }
            changed = true
        }
        if changed { save() }
    }

    func isMuted(_ block: BlockInfo) -> Bool {
        muted.contains(block.id.description)
    }

    func setMuted(_ block: BlockInfo, _ value: Bool) {
        if value {
            muted.insert(block.id.description)
        } else {
            muted.remove(block.id.description)
        }
        UserDefaults.standard.set(Array(muted), forKey: Self.mutedKey)
    }

    func markUnread(_ block: BlockInfo) {
        unread.insert(block.id.description)
        save()
    }

    func markAllSeen(_ blocks: [BlockInfo]) {
        for block in blocks { markSeen(block) }
    }

    private static func receipt(_ block: BlockInfo) -> String? {
        guard let since = block.activity.since, let state = block.activity.state else { return nil }
        return "\(block.id.description)@\(since)@\(state.rawValue)"
    }

    private func save() {
        UserDefaults.standard.set(seen, forKey: Self.seenKey)
        UserDefaults.standard.set(Array(unread), forKey: Self.unreadKey)
    }
}
