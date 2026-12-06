import SwiftUI
import WexClient

struct HostListView: View {
    @Environment(HostStore.self) private var store
    @Environment(ServerHub.self) private var hub
    @State private var isAdding = false
    @State private var isShowingTailnet = false
    @State private var isShowingSettings = false
    @State private var path: [SavedHost] = []
    @State private var editingHost: SavedHost?
    @State private var removing: SavedHost?
    @State private var isScanningFirst = false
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
                    .contextMenu {
                        Button("Edit…", systemImage: "pencil") { editingHost = host }
                        Button("Remove…", systemImage: "trash", role: .destructive) { removing = host }
                    }
                    .swipeActions {
                        Button("Remove", systemImage: "trash", role: .destructive) { removing = host }
                        Button("Edit", systemImage: "pencil") { editingHost = host }
                    }
                }
                .onMove(perform: store.move)
            }
            .overlay {
                if store.hosts.isEmpty {
                    FirstRunView {
                        isScanningFirst = true
                    } signIn: {
                        isShowingTailnet = true
                    } enterAddress: {
                        isAdding = true
                    }
                    .background(Color(.systemGroupedBackground))
                }
            }
            .navigationTitle("Wex")
            .navigationDestination(for: SavedHost.self) { host in
                if let session = hub.session(for: host) {
                    BlockListView(host: host, session: session)
                }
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
            .sheet(isPresented: $isScanningFirst) {
                AddHostView(startsScanning: true)
            }
            .sheet(item: $editingHost) { host in
                AddHostView(editing: host)
            }
            .confirmationDialog("Remove \(removing?.name ?? "")?", isPresented: isRemoving, titleVisibility: .visible, presenting: removing) { host in
                Button("Remove Server", role: .destructive) {
                    if let index = store.hosts.firstIndex(of: host) {
                        store.remove(atOffsets: [index])
                        path.removeAll { $0.id == host.id }
                    }
                }
            } message: { _ in
                Text("This removes the saved address. Sessions on the server keep running.")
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
        .onContinueUserActivity(TerminalActivity.type) { activity in
            IntentRouter.shared.pending = TerminalActivity.request(from: activity, hosts: store.hosts)
        }
        .onChange(of: IntentRouter.shared.pending, initial: true) { _, request in
            // A shortcut asked for a terminal: show its server; the block list opens it.
            guard let request, let host = store.hosts.first(where: { $0.id == request.host }) else { return }
            if path != [host] { path = [host] }
        }
    }

    private var isRemoving: Binding<Bool> {
        Binding { removing != nil } set: { if !$0 { removing = nil } }
    }
}
