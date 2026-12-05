import SwiftUI

@main
struct WexApp: App {
    @State private var hosts = HostStore()
    @State private var tailnet = Tailnet()
    @State private var settings = TerminalSettings()

    var body: some Scene {
        WindowGroup {
            HostListView()
                .environment(hosts)
                .environment(tailnet)
                .environment(settings)
        }
    }
}
