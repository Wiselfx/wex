import Foundation
import UserNotifications
import WexProtocol

/// Posts a local notification when a block's program starts waiting for the user, finishes
/// or fails, and when a program asks for one (OSC 9, OSC 777). Not for the block on screen.
/// Each ``AlertKind`` has its own switches. Tapping a notification opens its block. The app
/// icon badge counts blocks needing attention (``ActivityLedger``).
///
/// Each notification names the server and block it came from, so a program can't pass its
/// text off as another's. At most one per block every few seconds.
@MainActor
final class ActivityNotifier {
    static let shared = ActivityNotifier()
    private var lastPosted: [BlockID: Date] = [:]
    private static let interval: TimeInterval = 4
    var isEnabled: Bool { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
    static let enabledKey = "notifications.enabled"
    private var badgeCount = -1
    /// Blocks needing attention, per server.
    private var attention: [UUID: Int] = [:]

    /// Asks once for permission to notify.
    func requestAuthorization() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// A block's info changed from `old` to `new`.
    func activityChanged(from old: Activity?, to new: BlockInfo, host: SavedHost, shown: Bool) {
        guard !shown, new.activity.state != old?.state, let state = new.activity.state else { return }
        let text: String
        let kind: AlertKind
        switch state {
        case .blocked:
            switch new.activity.need {
            case .permission: text = String(localized: "Waiting for permission")
            case .question: text = String(localized: "Waiting for an answer")
            case .auth: text = String(localized: "Waiting for a password")
            case nil: text = String(localized: "Waiting for input")
            }
            kind = .waiting
        case .done:
            text = String(localized: "Done")
            kind = .done
        case .error:
            text = String(localized: "Failed")
            kind = .failed
        case .idle, .working: return
        }
        guard ActivityLedger.shared.claimAlert(new) else { return }
        let body = new.activity.message.isEmpty ? text : "\(text): \(new.activity.message)"
        post(block: new, host: host, body: body, kind: kind)
    }

    /// The program asked for a notification.
    func programNotification(block: BlockInfo, host: SavedHost, title: String, body: String, shown: Bool) {
        guard !shown, !ActivityLedger.shared.isMuted(block) else { return }
        let text = [title, body].filter { !$0.isEmpty }.joined(separator: ": ")
        guard !text.isEmpty else { return }
        post(block: block, host: host, body: text, kind: .message)
    }

    /// Sets the app icon badge to the number of blocks needing attention whose status
    /// counts toward it, over every server; `blocks` are `host`'s.
    func updateBadge(_ blocks: [BlockInfo], host: UUID) {
        let ledger = ActivityLedger.shared
        attention[host] = blocks.count { block in
            guard ledger.needsAttention(block) else { return false }
            return block.activity.state.flatMap { AlertKind($0) }?.badges ?? true
        }
        let count = attention.values.reduce(0, +)
        guard count != badgeCount else { return }
        badgeCount = count
        UNUserNotificationCenter.current().setBadgeCount(count) { _ in }
    }

    private func post(block: BlockInfo, host: SavedHost, body: String, kind: AlertKind) {
        guard isEnabled, kind.notifies else { return }
        let now = Date()
        if let last = lastPosted[block.id], now.timeIntervalSince(last) < Self.interval { return }
        lastPosted[block.id] = now
        let content = UNMutableNotificationContent()
        let name = block.displayName.isEmpty ? String(localized: "Terminal") : block.displayName
        content.title = name
        content.subtitle = host.name
        content.body = body
        content.threadIdentifier = block.id.description
        content.userInfo = ["block": block.id.description, "host": host.id.uuidString]
        if kind.playsSound { content.sound = .default }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
