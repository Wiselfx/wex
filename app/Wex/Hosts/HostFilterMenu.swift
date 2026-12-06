import SwiftUI

/// The host list's filter menu: all hosts, online hosts, a switch per host, and Add Host.
/// With one saved server only Add Host shows.
struct HostFilterMenu: View {
    let hosts: [SavedHost]
    @Binding var filter: HostFilter
    let addHost: () -> Void

    var body: some View {
        if hosts.count > 1 {
            Toggle("All Hosts", systemImage: "square.stack.3d.up", isOn: allHosts)
            Toggle("Online Hosts", systemImage: "bolt.horizontal", isOn: $filter.onlineOnly)
            ForEach(hosts) { host in
                Toggle(isOn: includes(host)) {
                    Label(host.name, systemImage: "server.rack")
                }
            }
            Divider()
        }
        Button(action: addHost) {
            Label("Add Host", systemImage: "globe")
            Text("A host name, or an HTTP or HTTPS address.")
        }
        .accessibilityIdentifier("bar-add-host")
    }

    private var allHosts: Binding<Bool> {
        Binding { filter.includesAll(hosts) } set: { filter.setAll(hosts, included: $0) }
    }

    private func includes(_ host: SavedHost) -> Binding<Bool> {
        Binding { filter.includes(host) } set: { filter.set(host, included: $0) }
    }
}
