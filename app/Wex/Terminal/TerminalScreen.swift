import SwiftUI
import WexProtocol

struct TerminalScreen: View {
    @State private var session: TerminalSession
    @Environment(\.scenePhase) private var scenePhase
    @Environment(TerminalSettings.self) private var settings
    @State private var composerHeight: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme
    private let block: BlockInfo
    private let server: ServerSession

    init(server: ServerSession, block: BlockInfo) {
        self.block = block
        self.server = server
        _session = State(initialValue: TerminalSession(server: server, block: block.id))
    }

    var body: some View {
        // The terminal tracks the keyboard itself (keyboard layout guide); the composer sits
        // above the keyboard, and the terminal keeps its last rows clear of it.
        ZStack(alignment: .bottom) {
            TerminalView(
                session: session, settings: settings,
                bottomInset: session.isComposing ? composerHeight : 0,
                theme: theme
            )
                .ignoresSafeArea(.keyboard)
                .ignoresSafeArea(.container, edges: .bottom)
                .overlay(alignment: .top) { banner }
            if session.isComposing {
                ComposerBar(session: session)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerHeight = $0 }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.25), value: session.isComposing)
        .background(Color(theme.background))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Compose", systemImage: "square.and.pencil") { session.isComposing.toggle() }
                Button("Show Keyboard", systemImage: "keyboard") {
                    session.isComposing = false
                    session.showKeyboard?()
                }
            }
        }
        .onAppear { server.shownBlock = block.id }
        .onDisappear {
            if server.shownBlock == block.id { server.shownBlock = nil }
            session.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { session.resume() }
        }
    }

    /// The block's current name, title or program.
    private var title: String {
        let name = (server.blocks.first { $0.id == block.id } ?? block).displayName
        return name.isEmpty ? String(localized: "Terminal") : name
    }

    private var theme: TerminalTheme { settings.theme(dark: colorScheme == .dark) }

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
