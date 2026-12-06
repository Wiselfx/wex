import SwiftUI
import WexClient

/// The saved servers, each with a dot while connected. Bottom: a glass row of Settings and
/// a capsule of search and filter (``ListBottomBar``); the filter menu picks which servers
/// show, and adds one. With no server saved, ``FirstRunView`` covers the list.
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
    @State private var query = ""
    @State private var isSearching = false
    @AppStorage("hosts.filter") private var filter = HostFilter()
    /// A `wex://add` link to confirm.
    @Binding var incoming: HostLink?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                ForEach(shownHosts) { host in
                    NavigationLink(value: host) {
                        HostRow(host: host, isOnline: isOnline(host))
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
                .onMove(perform: move)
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
                } else if let emptyReason {
                    ListMessage(emptyReason.text)
                }
            }
            .animation(Motion.fading(Motion.fade), value: emptyReason)
            .animation(Motion.fading(Motion.list), value: shownHosts.map(\.id))
            .safeAreaBar(edge: .bottom) {
                ListBottomBar(query: $query, isSearching: $isSearching, openSettings: { isShowingSettings = true }) {
                    HostFilterMenu(hosts: store.hosts, filter: $filter) { isAdding = true }
                }
            }
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbarBackgroundVisibility(.hidden, for: .bottomBar)
            .navigationTitle("Wex")
            .navigationDestination(for: SavedHost.self) { host in
                if let session = hub.session(for: host) {
                    BlockListView(host: host, session: session)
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

    /// The saved servers that pass the filter and the search.
    private var shownHosts: [SavedHost] {
        store.hosts.filter { host in
            filter.admits(host, isOnline: isOnline(host)) && matches(host)
        }
    }

    /// The search text without surrounding white space.
    private var needle: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Passes the search (name, address).
    private func matches(_ host: SavedHost) -> Bool {
        needle.isEmpty || host.name.localizedStandardContains(needle) || host.url.absoluteString.localizedStandardContains(needle)
    }

    private func isOnline(_ host: SavedHost) -> Bool {
        hub.session(for: host)?.state.isConnected ?? false
    }

    private var emptyReason: HostEmptyReason? {
        HostEmptyReason(
            hasRows: !shownHosts.isEmpty, isSearching: !needle.isEmpty,
            isNoneSelected: filter.excludesAll(store.hosts), isOnlineOnly: filter.onlineOnly,
            isAllSelected: filter.includesAll(store.hosts)
        )
    }

    /// Reordering applies to the whole list, so only while it shows all of it.
    private func move(from source: IndexSet, to destination: Int) {
        guard shownHosts.count == store.hosts.count else { return }
        store.move(fromOffsets: source, toOffset: destination)
    }

    private var isRemoving: Binding<Bool> {
        Binding { removing != nil } set: { if !$0 { removing = nil } }
    }
}
