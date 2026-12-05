import SwiftUI
import WexClient
import UserNotifications

@main
struct WexApp: App {
    @State private var hosts = HostStore()
    @State private var tailnet = Tailnet()
    @State private var settings = TerminalSettings()
    @State private var incoming: HostLink?

    init() {
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
    }

    var body: some Scene {
        WindowGroup {
            HostListView(incoming: $incoming)
                .onOpenURL { url in incoming = HostLink(url) }
                .modifier(AppAppearance(settings: settings))
                .environment(hosts)
                .environment(tailnet)
                .environment(settings)
        }
    }
}
