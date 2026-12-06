import Foundation
import UserNotifications
import WexProtocol

/// Shows activity notifications as banners while the app is in front too (they are only
/// posted for blocks not on screen), and opens a notification's block when it is tapped.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = NotificationPresenter()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard let host = (info["host"] as? String).flatMap(UUID.init(uuidString:)),
              let block = (info["block"] as? String).flatMap({ BlockID($0) })
        else { return }
        await MainActor.run {
            IntentRouter.shared.pending = TerminalRequest(host: host, block: block)
        }
    }
}
