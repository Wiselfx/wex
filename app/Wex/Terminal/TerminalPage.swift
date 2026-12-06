import Ghostty
import QuickLook
import SwiftUI
import WexProtocol

/// One block's terminal, composer and toolbar. ``TerminalScreen`` swaps pages when the
/// block changes; a split canvas shows several, and only the active one has the toolbar
/// and takes the keyboard.
struct TerminalPage: View {
    @State private var session: TerminalSession
    @Environment(\.scenePhase) private var scenePhase
    @Environment(TerminalSettings.self) private var settings
    @State private var composerHeight: CGFloat = 0
    /// A forwarded port open in the in-app browser.
    @State private var page: ForwardedPage?
    @State private var portError: String?
    @Environment(\.colorScheme) private var colorScheme
    private let block: BlockInfo
    private let server: ServerSession

    private let opensKeyboard: Bool
    private let isActive: Bool
    private let onTouch: (() -> Void)?
    private let onSwitch: (BlockSwitch, _ hadKeyboard: Bool) -> Void
    private let onShown: (TerminalSession) -> Void

    init(
        server: ServerSession, block: BlockInfo, opensKeyboard: Bool, isActive: Bool = true,
        onTouch: (() -> Void)? = nil,
        onShown: @escaping (TerminalSession) -> Void,
        onSwitch: @escaping (BlockSwitch, Bool) -> Void
    ) {
        self.onShown = onShown
        self.block = block
        self.server = server
        self.opensKeyboard = opensKeyboard
        self.isActive = isActive
        self.onTouch = onTouch
        self.onSwitch = onSwitch
        _session = State(initialValue: server.terminals.session(for: block.id, server: server))
    }

    var body: some View {
        // The terminal tracks the keyboard itself (keyboard layout guide); the composer sits
        // above the keyboard, and the terminal keeps its last rows clear of it.
        ZStack(alignment: .bottom) {
            TerminalView(
                session: session, settings: settings,
                bottomInset: session.isComposing ? composerHeight : 0,
                theme: theme,
                takesFocus: isActive
            )
                .ignoresSafeArea(.keyboard)
                .ignoresSafeArea(.container, edges: .bottom)
                .overlay(alignment: .top) {
                    VStack {
                        banner
                        if !session.inserting.isEmpty { UploadBanner(attachments: session.inserting) }
                        if let name = session.downloading {
                            DownloadBanner(name: name, progress: session.downloadProgress) { session.cancelDownload() }
                        }
                    }
                    .animation(Motion.fading(.snappy), value: session.inserting.isEmpty)
                    .animation(Motion.fading(.snappy), value: session.downloading)
                }
            if session.isComposing {
                ComposerBar(session: session)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerHeight = $0 }
                    .transition(.moving(.move(edge: .bottom).combined(with: .opacity)))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if session.isScrolledBack {
                Button("Scroll to Bottom", systemImage: "arrow.down") { session.scrollToLive?() }
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: .circle)
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                    .padding(.trailing, 16)
                    .padding(.bottom, (session.isComposing ? composerHeight : 0) + 16)
                    .transition(.moving(.scale(scale: 0.6).combined(with: .opacity)))
            }
        }
        .animation(Motion.fading(.snappy), value: session.isScrolledBack)
        .animation(Motion.fading(.smooth(duration: 0.25)), value: session.isComposing)
        .background(Color(theme.background))
        .toolbar {
            if isActive {
                toolbarItems
            }
        }
        .attachmentPickers(source: $session.insertSource) { attachments in
            Task { await session.insert(attachments) }
        } failed: { session.uploadError = $0 }
        .alert("Upload Failed", isPresented: hasUploadError) {
        } message: {
            Text(session.uploadError ?? "")
        }
        .alert(hasControlCharacters ? "Paste Text with Control Characters?" : "Paste Multiple Lines?", isPresented: hasUnsafePaste) {
            Button("Paste") { session.confirmUnsafePaste() }
            Button("Cancel", role: .cancel) { session.unsafePaste = nil }
        } message: {
            if hasControlCharacters {
                Text("The copied text holds control characters, such as escape sequences. The paste turns them into spaces, so what arrives differs from what was copied.")
            } else {
                Text("The program reads pasted text as typing, so each of the \(lineCount) lines may run as a command.")
            }
        }
        .alert("Not Pasted", isPresented: hasPasteError) {
        } message: {
            Text(session.pasteError ?? "")
        }
        .onChange(of: session.forwardedPage) { _, requested in
            guard let requested else { return }
            page = requested
            session.forwardedPage = nil
        }
        .sheet(item: $page) { page in
            SafariView(url: page.url)
                .ignoresSafeArea()
        }
        .alert("Cannot Open Port", isPresented: hasPortError) {
        } message: {
            Text(portError ?? "")
        }
        .alert("Could Not Open", isPresented: hasDownloadError) {
        } message: {
            Text(session.downloadError ?? "")
        }
        .quickLookPreview($session.preview)
        .onAppear {
            server.terminals.show(block.id)
            session.onSwitchBlock = { [session] request in onSwitch(request, session.hasKeyboard?() ?? false) }
            session.onOpenPort = { port, host in openPort(port, host: host) }
            session.onTouched = onTouch
            if isActive { activate() }
        }
        .task {
            // Keeps the keyboard up across a block switch, and on return to a terminal left
            // with it up.
            if isActive, opensKeyboard || settings.keepsKeyboardOpen && server.keyboardBlocks.contains(block.id) {
                session.showKeyboard?()
            }
        }
        .onChange(of: isActive) { _, active in
            guard active else { return }
            activate()
            if opensKeyboard { session.showKeyboard?() }
        }
        .onDisappear {
            if server.shownBlock == block.id { server.shownBlock = nil }
            if session.wantsKeyboard {
                server.keyboardBlocks.insert(block.id)
            } else {
                server.keyboardBlocks.remove(block.id)
            }
            server.terminals.hide(block.id, existing: server.blocks.map(\.id))
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                session.resume()
                if isActive { server.markSeen(block.id) }
                if isActive, settings.keepsKeyboardOpen, session.wantsKeyboard, session.hasKeyboard?() == false {
                    session.showKeyboard?()
                }
            }
        }
    }

    @ToolbarContentBuilder private var toolbarItems: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Compose", systemImage: "square.and.pencil") { session.isComposing.toggle() }
            Button("Show Keyboard", systemImage: "keyboard") {
                session.isComposing = false
                session.showKeyboard?()
            }
            Menu("More", systemImage: "ellipsis") {
                Section {
                    Button("Insert Photo…", systemImage: "photo") { session.insertSource = .photos }
                    Button("Insert File…", systemImage: "doc") { session.insertSource = .files }
                }
                .menuActionDismissBehavior(.enabled)
                Section {
                    Button("Find…", systemImage: "magnifyingglass") { session.perform?(.find) }
                }
                .menuActionDismissBehavior(.enabled)
                if !block.ports.isEmpty {
                    Section("Ports") {
                        ForEach(block.ports, id: \.self) { port in
                            Button("Open Port \(String(port))", systemImage: "globe") { openPort(port) }
                        }
                    }
                    .menuActionDismissBehavior(.enabled)
                }
                Section {
                    Button("Previous Prompt", systemImage: "chevron.up") { session.perform?(.previousPrompt) }
                    Button("Next Prompt", systemImage: "chevron.down") { session.perform?(.nextPrompt) }
                }
                Section {
                    Button("Scroll to Top", systemImage: "arrow.up.to.line") { session.perform?(.top) }
                    Button("Scroll to Bottom", systemImage: "arrow.down.to.line") { session.perform?(.bottom) }
                }
            }
            .menuActionDismissBehavior(.disabled)
        }
    }

    /// Forwards `port` (on `host` as the server reaches it, else the server's loopback) to
    /// this device and shows it in the in-app browser.
    private func openPort(_ port: UInt16, host: String? = nil) {
        Task {
            do {
                page = ForwardedPage(target: ForwardTarget(host: host, port: port), url: try await server.forward(port, host: host))
            } catch {
                portError = error.localizedDescription
            }
        }
    }

    private var hasPortError: Binding<Bool> {
        Binding { portError != nil } set: { if !$0 { portError = nil } }
    }

    private var hasUnsafePaste: Binding<Bool> {
        Binding { session.unsafePaste != nil } set: { if !$0 { session.unsafePaste = nil } }
    }

    private var hasControlCharacters: Bool {
        session.unsafePaste.map(TerminalSession.hasControlCharacters) ?? false
    }

    private var hasPasteError: Binding<Bool> {
        Binding { session.pasteError != nil } set: { if !$0 { session.pasteError = nil } }
    }

    private var lineCount: Int {
        (session.unsafePaste ?? "").split(whereSeparator: \.isNewline).count
    }

    private var hasDownloadError: Binding<Bool> {
        Binding { session.downloadError != nil } set: { if !$0 { session.downloadError = nil } }
    }

    private var hasUploadError: Binding<Bool> {
        Binding { session.uploadError != nil } set: { if !$0 { session.uploadError = nil } }
    }

    /// The page became the one that acts: toolbar, palette and notifications.
    private func activate() {
        server.shownBlock = block.id
        onShown(session)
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
            // Shown only if the stream stays down a moment, so a quick reconnect doesn't flash.
            DelayedAppearance(delay: .milliseconds(800)) {
                Button {
                    server.reconnectNow()
                    session.resume()
                } label: {
                    notice(
                        server.isOnline ? "Reconnecting… Tap to retry now" : "No network. Reconnects when it returns",
                        systemImage: server.isOnline ? "arrow.clockwise" : "wifi.slash"
                    )
                }
                .buttonStyle(.plain)
                .disabled(!server.isOnline)
                .accessibilityHint(server.isOnline ? "Retries the connection now." : "")
            }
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
