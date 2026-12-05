import SwiftUI
import WexProtocol

struct BlockListView: View {
    @State private var session: ServerSession
    @Environment(Tailnet.self) private var tailnet
    @State private var openBlock: BlockInfo?
    @State private var actionError = ""
    @State private var isShowingError = false
    @State private var attempt = 0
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
            ForEach(session.blocks) { block in
                Button {
                    openBlock = block
                } label: {
                    BlockRow(block: block)
                }
                .swipeActions {
                    Button("Close", systemImage: "xmark", role: .destructive) {
                        Task { await close(block) }
                    }
                }
            }
        }
        .navigationTitle(host.name)
        .navigationDestination(item: $openBlock) { block in
            TerminalScreen(server: session, block: block)
        }
        .toolbar {
            Button("New Terminal", systemImage: "plus") {
                Task { await create() }
            }
            .disabled(!isConnected)
        }
        .alert("Request Failed", isPresented: $isShowingError) {
        } message: {
            Text(actionError)
        }
        .task(id: attempt) {
            await session.run(tailnet: tailnet)
        }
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

    private func close(_ block: BlockInfo) async {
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
