import SwiftUI

@main
struct WexApp: App {
    @State private var hosts = HostStore()

    var body: some Scene {
        WindowGroup {
            HostListView()
                .environment(hosts)
        }
    }
}
