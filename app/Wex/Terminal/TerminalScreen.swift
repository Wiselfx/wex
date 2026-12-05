import SwiftUI
import WexProtocol

struct TerminalScreen: View {
    @State private var session: TerminalSession
    @Environment(\.scenePhase) private var scenePhase
    @Environment(TerminalSettings.self) private var settings
    private let block: BlockInfo

    init(server: ServerSession, block: BlockInfo) {
        self.block = block
        _session = State(initialValue: TerminalSession(server: server, block: block.id))
    }

    var body: some View {
        // The terminal tracks the keyboard itself (keyboard layout guide).
        TerminalView(session: session, settings: settings)
            .ignoresSafeArea(.keyboard)
            .ignoresSafeArea(.container, edges: .bottom)
            .overlay(alignment: .top) { banner }
            .background(.black)
        .navigationTitle(block.title.isEmpty ? String(localized: "Terminal") : block.title)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { session.stop() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { session.resume() }
        }
    }

    @ViewBuilder private var banner: some View {
        switch session.state {
        case .connecting:
            ProgressView()
                .padding()
        case .live:
            EmptyView()
        case .reconnecting:
            notice("Reconnecting…", systemImage: "arrow.clockwise")
        case let .exited(code):
            notice("Exited with code \(code)", systemImage: "stop.circle")
        case .closed:
            notice("This terminal was closed", systemImage: "xmark.circle")
        }
    }

    private func notice(_ text: LocalizedStringKey, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .padding(8)
            .background(.regularMaterial, in: .capsule)
            .padding()
    }
}
