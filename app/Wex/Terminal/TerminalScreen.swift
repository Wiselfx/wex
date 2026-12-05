import SwiftUI
import WexProtocol

struct TerminalScreen: View {
    @State private var session: TerminalSession
    private let block: BlockInfo

    init(server: ServerSession, block: BlockInfo) {
        self.block = block
        _session = State(initialValue: TerminalSession(server: server, block: block.id))
    }

    var body: some View {
        VStack(spacing: 0) {
            TerminalView(session: session)
                .overlay(alignment: .top) { banner }
            KeyBar(session: session)
        }
        .background(.black)
        .navigationTitle(block.title.isEmpty ? String(localized: "Terminal") : block.title)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { session.stop() }
    }

    @ViewBuilder private var banner: some View {
        switch session.status {
        case .attaching:
            ProgressView()
                .padding()
        case .live:
            EmptyView()
        case let .exited(code):
            Label("Exited with code \(code)", systemImage: "stop.circle")
                .padding(8)
                .background(.regularMaterial, in: .capsule)
                .padding()
        case let .failed(message):
            Label(message, systemImage: "exclamationmark.triangle")
                .padding(8)
                .background(.regularMaterial, in: .capsule)
                .padding()
        }
    }
}
