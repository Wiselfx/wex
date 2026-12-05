import SwiftUI
import WexClient

struct HostListView: View {
    @Environment(HostStore.self) private var store
    @State private var isAdding = false
    @State private var isShowingTailnet = false
    @State private var isShowingSettings = false
    @State private var path: [SavedHost] = []
    /// A `wex://add` link to confirm.
    @Binding var incoming: HostLink?

    var body: some View {
        NavigationStack(path: $path) {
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
                        Text("No wex-server addresses stored.")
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
                ToolbarItem(placement: .topBarLeading) {
                    Button("Tailnet", systemImage: "network") { isShowingTailnet = true }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Server", systemImage: "plus") { isAdding = true }
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button("Settings", systemImage: "gear") { isShowingSettings = true }
                }
            }
            .sheet(isPresented: $isAdding) {
                AddHostView()
            }
            .sheet(item: $incoming) { link in
                AddHostView(link: link)
            }
            .sheet(isPresented: $isShowingTailnet) {
                TailnetView()
            }
            .sheet(isPresented: $isShowingSettings) {
                SettingsView()
            }
        }
        .onChange(of: IntentRouter.shared.pending, initial: true) { _, request in
            // A shortcut asked for a terminal: show its server; the block list opens it.
            guard let request, let host = store.hosts.first(where: { $0.id == request.host }) else { return }
            if path != [host] { path = [host] }
        }
    }
}
