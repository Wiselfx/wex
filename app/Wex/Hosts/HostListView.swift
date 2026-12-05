import SwiftUI

struct HostListView: View {
    @Environment(HostStore.self) private var store
    @State private var isAdding = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.hosts) { host in
                    NavigationLink(value: host) {
                        VStack(alignment: .leading) {
                            Text(host.name)
                            Text(host.url.absoluteString)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete(perform: store.remove)
            }
            .overlay {
                if store.hosts.isEmpty {
                    ContentUnavailableView {
                        Label("No Servers", systemImage: "server.rack")
                    } description: {
                        Text("Add the address of a Wex server, such as the one `tailscale serve` shows.")
                    } actions: {
                        Button("Add Server") { isAdding = true }
                    }
                }
            }
            .navigationTitle("Wex")
            .navigationDestination(for: SavedHost.self) { host in
                BlockListView(host: host)
            }
            .toolbar {
                Button("Add Server", systemImage: "plus") { isAdding = true }
            }
            .sheet(isPresented: $isAdding) {
                AddHostView()
            }
        }
    }
}
