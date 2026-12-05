import Foundation
import UserNotifications
import WexProtocol

/// Posts a local notification when a block's program starts waiting for the user, finishes
/// or fails, and when a program asks for one (OSC 9, OSC 777). Not for the block on screen.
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

    /// Asks once for permission to notify.
    func requestAuthorization() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// A block's info changed from `old` to `new`.
    func activityChanged(from old: Activity?, to new: BlockInfo, server: String, shown: Bool) {
        guard !shown, new.activity.state != old?.state, let state = new.activity.state else { return }
        let text: String
        switch state {
        case .blocked:
            switch new.activity.need {
            case .permission: text = String(localized: "Waiting for permission")
            case .question: text = String(localized: "Waiting for an answer")
            case .auth: text = String(localized: "Waiting for a password")
            case nil: text = String(localized: "Waiting for input")
            }
        case .done: text = String(localized: "Done")
        case .error: text = String(localized: "Failed")
        case .idle, .working: return
        }
        let body = new.activity.message.isEmpty ? text : "\(text): \(new.activity.message)"
        post(block: new, server: server, body: body, sound: state != .done)
    }

    /// The program asked for a notification.
    func programNotification(block: BlockInfo, server: String, title: String, body: String, shown: Bool) {
        guard !shown else { return }
        let text = [title, body].filter { !$0.isEmpty }.joined(separator: ": ")
        guard !text.isEmpty else { return }
        post(block: block, server: server, body: text, sound: true)
    }

    private func post(block: BlockInfo, server: String, body: String, sound: Bool) {
        guard isEnabled else { return }
        let now = Date()
        if let last = lastPosted[block.id], now.timeIntervalSince(last) < Self.interval { return }
        lastPosted[block.id] = now
        let content = UNMutableNotificationContent()
        let name = block.displayName.isEmpty ? String(localized: "Terminal") : block.displayName
        content.title = name
        content.subtitle = server
        content.body = body
        content.threadIdentifier = block.id.description
        content.userInfo = ["block": block.id.description]
        if sound { content.sound = .default }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
