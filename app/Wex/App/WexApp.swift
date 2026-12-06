import SwiftUI
import WexClient
import UserNotifications

@main
struct WexApp: App {
    @State private var hosts = HostStore()
    @State private var tailnet = Tailnet()
    @State private var settings = TerminalSettings()
    @State private var incoming: HostLink?
    @State private var hub = ServerHub()
    @Environment(\.scenePhase) private var scenePhase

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
                .environment(hub)
                .onChange(of: hosts.hosts, initial: true) { hub.sync(hosts.hosts, tailnet: tailnet) }
                .task(id: hosts.hosts.isEmpty) {
                    // Every saved server can notify, not only the one on screen.
                    if !hosts.hosts.isEmpty { await ActivityNotifier.shared.requestAuthorization() }
                }
        }
        .onChange(of: tailnet.state.isRunning) { _, running in
            if running { hub.reconnectNow() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            tailnet.resume()
            hub.resume()
        }
    }
}
