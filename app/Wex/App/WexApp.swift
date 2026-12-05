import SwiftUI
import UserNotifications

@main
struct WexApp: App {
    @State private var hosts = HostStore()
    @State private var tailnet = Tailnet()
    @State private var settings = TerminalSettings()

    init() {
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
    }

    var body: some Scene {
        WindowGroup {
            HostListView()
                .environment(hosts)
                .environment(tailnet)
                .environment(settings)
        }
    }
}
