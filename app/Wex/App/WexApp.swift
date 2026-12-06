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

    /// The app's shared models and appearance, for every window.
    private func shared(_ content: some View) -> some View {
        content
            .modifier(AppAppearance(settings: settings))
            .environment(hosts)
            .environment(tailnet)
            .environment(settings)
            .environment(hub)
    }

    var body: some Scene {
        WindowGroup {
            shared(HostListView(incoming: $incoming))
                .onOpenURL { url in incoming = HostLink(url) }
                .onChange(of: hosts.hosts, initial: true) { hub.sync(hosts.hosts, tailnet: tailnet) }
                .task(id: hosts.hosts.isEmpty) {
                    // Every saved server can notify, not only the one on screen.
                    if !hosts.hosts.isEmpty { await ActivityNotifier.shared.requestAuthorization() }
                }
        }
        WindowGroup("Terminal", id: TerminalWindow.sceneID, for: TerminalWindowTarget.self) { $target in
            shared(TerminalWindow(target: target))
        }
        .onChange(of: tailnet.state.isRunning) { _, running in
            if running { hub.reconnectNow() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { hub.beginBackgroundGrace() }
            guard phase == .active else { return }
            tailnet.resume()
            hub.resume()
        }
    }
}
