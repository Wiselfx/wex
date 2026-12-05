import SwiftUI
import WexProtocol

/// A server's blocks: what runs in each, and what it needs. Blocks waiting for the user
/// come first when sorted by activity.
struct BlockListView: View {
    @State private var session: ServerSession
    @Environment(Tailnet.self) private var tailnet
    @State private var openBlock: BlockInfo?
    @State private var actionError = ""
    @State private var isShowingError = false
    @State private var attempt = 0
    @State private var renaming: BlockInfo?
    @State private var newName = ""
    @State private var closing: BlockInfo?
    @State private var isRenaming = false
    @State private var isClosing = false
    @AppStorage("blocks.sortByActivity") private var sortByActivity = true
    private let host: SavedHost

    init(host: SavedHost) {
        self.host = host
        _session = State(initialValue: ServerSession(host: host))
    }

    var body: some View {
        List {
            switch session.state {
            case .connecting:
                ProgressView("Connecting")
            case let .failed(message):
                Section {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    Button("Retry") { attempt += 1 }
                }
            case .connected:
                EmptyView()
            }
            ForEach(blocks) { block in
                Button {
                    openBlock = block
                } label: {
                    BlockRow(block: block)
                }
                .foregroundStyle(.primary)
                .swipeActions {
                    Button("Close", systemImage: "xmark", role: .destructive) { confirmClose(block) }
                    Button("Rename", systemImage: "pencil") { startRename(block) }
                        .tint(.indigo)
                }
                .contextMenu {
                    Button("Rename", systemImage: "pencil") { startRename(block) }
                    Button("Close", systemImage: "xmark", role: .destructive) { confirmClose(block) }
                }
            }
        }
        .animation(.default, value: blocks.map(\.id))
        .overlay {
            if isConnected, session.blocks.isEmpty {
                ContentUnavailableView {
                    Label("No Terminals", systemImage: "apple.terminal")
                } actions: {
                    Button("New Terminal") { Task { await create() } }
                }
            }
        }
        .navigationTitle(host.name)
        .navigationDestination(item: $openBlock) { block in
            TerminalScreen(server: session, block: block)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Terminal", systemImage: "plus") {
                    Task { await create() }
                }
                .disabled(!isConnected)
            }
            ToolbarItem(placement: .secondaryAction) {
                Toggle("Sort by Activity", systemImage: "arrow.up.arrow.down", isOn: $sortByActivity)
            }
        }
        .alert("Rename Terminal", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Rename") { Task { await rename() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("An empty name shows the program's title.")
        }
        .confirmationDialog("Close Terminal?", isPresented: $isClosing, titleVisibility: .visible, presenting: closing) { block in
            Button("Close", role: .destructive) { Task { await close(block) } }
        } message: { block in
            Text("Ends \(block.process.isEmpty ? "the program" : block.process) and its history.")
        }
        .alert("Request Failed", isPresented: $isShowingError) {
        } message: {
            Text(actionError)
        }
        .task(id: attempt) {
            await session.run(tailnet: tailnet)
        }
        .task {
            await ActivityNotifier.shared.requestAuthorization()
        }
    }

    /// Creation order, or by what needs the user first.
    private var blocks: [BlockInfo] {
        guard sortByActivity else { return session.blocks }
        return session.blocks.enumerated().sorted { a, b in
            let (ra, rb) = (Self.rank(a.element), Self.rank(b.element))
            return ra != rb ? ra > rb : a.offset < b.offset
        }.map(\.element)
    }

    private static func rank(_ block: BlockInfo) -> Int {
        switch block.activity.state {
        case .blocked: 5
        case .error: 4
        case .done: 3
        case .working: 2
        case .idle, nil: block.state == .exited ? 0 : 1
        }
    }

    private func startRename(_ block: BlockInfo) {
        newName = block.name
        renaming = block
        isRenaming = true
    }

    private func confirmClose(_ block: BlockInfo) {
        closing = block
        isClosing = true
    }

    private var isConnected: Bool {
        if case .connected = session.state { true } else { false }
    }

    private func create() async {
        do {
            openBlock = try await session.createBlock()
        } catch {
            show(error)
        }
    }

    private func rename() async {
        guard let block = renaming else { return }
        renaming = nil
        do {
            try await session.renameBlock(block.id, to: newName.trimmingCharacters(in: .whitespaces))
        } catch {
            show(error)
        }
    }

    private func close(_ block: BlockInfo) async {
        closing = nil
        do {
            try await session.closeBlock(block.id)
        } catch {
            show(error)
        }
    }

    private func show(_ error: any Error) {
        actionError = error.localizedDescription
        isShowingError = true
    }
}
