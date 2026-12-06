import SwiftUI
import UIKit
import WexClient
import WexProtocol

/// The terminal of one block, switchable to the server's other blocks: title menu, window
/// taskbar, two-finger swipe, ⌘[ ⌘], ⌘1 to ⌘9 and the command palette. Pages slide in the
/// direction of travel.
///
/// Chrome: the system back button; the title (program, name, session) with its menu of
/// windows and panes; one More menu. The session's windows sit in a taskbar at the bottom,
/// above the keyboard while it shows. Pulling down from the top bar opens the command
/// palette. Nothing else floats over the terminal.
///
/// A block in a session window switches among that window's panes, in layout order. A
/// detached block switches among detached blocks. On a wide screen a window's panes show
/// side by side in a ``PaneCanvas``; on a phone they page under the finger in a
/// ``PaneCarousel``. The shown block is the focused pane.
struct TerminalScreen: View {
    private let server: ServerSession
    @Environment(TerminalSettings.self) private var settings
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dismiss) private var dismiss
    @State private var blockID: BlockID
    @State private var forward = true
    @State private var opensKeyboard = false
    /// The shown page's session.
    @State private var session: TerminalSession?
    @State private var showsPalette = false
    /// The terminal had the keyboard when the palette opened: it gets it back when the
    /// palette closes (the palette's search field takes it meanwhile).
    @State private var paletteTookKeyboard = false
    /// Chosen in the palette; runs when its sheet has gone.
    @State private var pendingCommand: PaletteCommand?
    @State private var showsSettings = false
    @State private var showsOverview = false
    @State private var showsConnectionInfo = false
    @State private var history = PaneHistory()
    @State private var isRenaming = false
    @State private var newName = ""
    @State private var renamingWindow: WindowView?
    @State private var isRenamingWindow = false
    @State private var newWindowLabel = ""
    @State private var actionError: String?
    @State private var isRenamingSession = false
    @State private var newSessionLabel = ""
    @State private var isConfirmingCloseSession = false
    /// How far a pull from the top bar has gone; 0 when none.
    @State private var pull: CGFloat = 0
    /// The window position hint shows after a window switch, until this task ends.
    @State private var positionHint: Task<Void, Never>?
    @State private var showsPositionHint = false
    /// The pane carousel's paged position, for the taskbar's pane segments.
    @State private var paneScroll = PaneScroll()
    private let initial: BlockInfo

    init(server: ServerSession, block: BlockInfo) {
        self.server = server
        initial = block
        _blockID = State(initialValue: block.id)
    }

    var body: some View {
        ZStack {
            if let canvas {
                PaneCanvas(window: canvas.window, focused: blockID, title: name(of:)) { action in
                    perform(action)
                } resize: { divider, ratio in
                    await resize(divider, to: ratio, in: canvas.session.id)
                } pane: { id in
                    paneContent(id)
                }
                .id(canvas.window.id)
                .transition(.moving(slide))
            } else if let place {
                PaneCarousel(panes: place.window.layout.blocks, shown: blockID, scroll: paneScroll) { id in
                    show(id, keepingKeyboard: hasKeyboard)
                } newPane: {
                    run(.splitRight)
                } pane: { id in
                    paneContent(id)
                }
                .id(place.window.id)
                .transition(.moving(slide))
            } else {
                page(block, isActive: true)
                    .id(blockID)
                    .transition(.moving(slide))
            }
        }
        .clipped()
        .overlay(alignment: .bottom) {
            if showsTaskbar {
                WindowTaskbar(
                    windows: place?.session.windows ?? [], current: place?.window.id, blocks: server.blocks,
                    panes: canvas == nil ? place?.window.layout.blocks ?? [] : [], pane: blockID, scroll: paneScroll,
                    selectPane: { show($0, keepingKeyboard: hasKeyboard) }
                ) { window in
                    show(window.focusedBlock, keepingKeyboard: hasKeyboard)
                } newWindow: {
                    run(.newWindow)
                } renameWindow: { window in
                    startRenameWindow(window)
                } closeWindow: { window in
                    Task { await closeWindow(window) }
                }
                .padding(.bottom, Self.taskbarGap)
                .transition(.moving(.move(edge: .bottom).combined(with: .opacity)))
            }
        }
        .animation(Motion.moving(Motion.screen), value: showsTaskbar)
        .overlay(alignment: .top) {
            if pull > 0 {
                PullIndicator(distance: pull)
            }
        }
        .overlay(alignment: .topTrailing) {
            if showsPositionHint, let place, place.session.windows.count > 1 {
                WindowPositionHint(windows: place.session.windows, current: place.window.id)
                    .padding(.top, 8)
                    .padding(.trailing, 12)
                    .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .topTrailing)))
            }
        }
        .onChange(of: place?.window.id) { old, new in
            guard old != nil, new != nil, old != new else { return }
            flashPositionHint()
        }
        .background {
            TopBarPull { distance in
                pull = distance
            } ended: { armed in
                withAnimation(Motion.moving(.spring(response: 0.3, dampingFraction: 0.85))) { pull = 0 }
                if armed { openPalette() }
            }
        }
        .navigationTitle(name(of: blockID))
        .navigationBarTitleDisplayMode(.inline)
        .statusBarHidden(settings.hidesStatusBar)
        .overlay(alignment: .top) {
            UndoCloseBanner(server: server, edge: .top) { reopened in
                show(reopened.id, keepingKeyboard: session?.hasKeyboard?() ?? false)
            } failed: { actionError = $0.localizedDescription }
        }
        .animation(Motion.fading(Motion.state), value: server.lastClosed)
        .onChange(of: blockID, initial: true) { history.visit(blockID) }
        .userActivity(TerminalActivity.type) { activity in
            TerminalActivity.describe(activity, host: server.host, block: block)
        }
        .onChange(of: server.focusRequest) { _, request in
            if let request, request.block != blockID {
                show(request.block, keepingKeyboard: session?.hasKeyboard?() ?? false)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                TerminalTitleMenu(
                    block: block, title: name(of: blockID), subtitle: subtitle, place: place,
                    detached: server.detachedBlocks, name: name(of:), act: perform
                )
            }
            ToolbarItem(placement: .topBarTrailing) {
                TerminalMoreMenu(
                    inWindow: place != nil,
                    paneCount: place?.window.layout.blocks.count ?? 1,
                    windowIndex: place.flatMap { place in place.session.windows.firstIndex { $0.id == place.window.id } } ?? 0,
                    windowCount: place?.session.windows.count ?? 1,
                    ports: block.ports,
                    offersKeyboard: !settings.opensKeyboardOnTap,
                    act: perform
                )
            }
        }
        .overlay(alignment: .top) {
            if showsPalette {
                ZStack(alignment: .top) {
                    Color.black.opacity(0.3)
                        .ignoresSafeArea()
                        .onTapGesture(perform: closePalette)
                        .transition(.opacity)
                    CommandPalette(
                        blocks: server.blocks, current: blockID, commands: commands, context: context(of:),
                        listening: block.ports, portCommand: { portCommand($0, host: $1) }
                    ) { id in
                        show(id, keepingKeyboard: paletteTookKeyboard)
                    } chose: { command in
                        pendingCommand = command
                    } close: {
                        closePalette()
                    }
                    .frame(maxWidth: 580, minHeight: 200, maxHeight: 520)
                    .glassEffect(.regular, in: .rect(cornerRadius: 30))
                    .clipShape(.rect(cornerRadius: 30))
                    .shadow(color: .black.opacity(0.18), radius: 24, y: 12)
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    // Clear of the keyboard by a margin.
                    .padding(.bottom, 10)
                    .transition(.moving(.move(edge: .top).combined(with: .opacity)))
                }
            }
        }
        .animation(Motion.moving(Motion.screen), value: showsPalette)
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .sheet(isPresented: $showsConnectionInfo) { ConnectionInfoView(session: server) }
        .sheet(isPresented: $showsOverview) {
            WindowOverview(sessions: server.sessions, blocks: server.blocks, current: blockID) { id in
                show(id, keepingKeyboard: false)
            }
        }
        .alert("Rename Terminal", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Rename") { Task { await rename() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("An empty name shows the program's title.")
        }
        .alert("Rename Window", isPresented: $isRenamingWindow) {
            TextField("Label", text: $newWindowLabel)
            Button("Rename") { Task { await renameWindow() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("An empty label restores the default.")
        }
        .alert("Rename Session", isPresented: $isRenamingSession) {
            TextField("Label", text: $newSessionLabel)
            Button("Rename") { Task { await renameSession() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("An empty label restores the default.")
        }
        .confirmationDialog("Close this session?", isPresented: $isConfirmingCloseSession, titleVisibility: .visible) {
            Button("Close Session", role: .destructive) { Task { await closeSession() } }
        } message: {
            Text("Every window and terminal in the session ends.")
        }
        .alert("Request Failed", isPresented: hasActionError) {
        } message: {
            Text(actionError ?? "")
        }
    }

    private var block: BlockInfo {
        server.blocks.first { $0.id == blockID } ?? initial
    }

    /// The shown block's window when its panes show side by side: wide screens only.
    private var canvas: (session: SessionView, window: WindowView)? {
        sizeClass == .regular ? place : nil
    }

    /// Space between the taskbar and the bottom it sits on.
    private static let taskbarGap: CGFloat = 4

    /// The taskbar shows unless the composer has the bottom.
    private var showsTaskbar: Bool {
        !(session?.isComposing ?? false)
    }

    /// "Session › Window" under the title; "Terminal" for a detached block.
    private var subtitle: String {
        guard let place else { return String(localized: "Detached") }
        let panes = place.window.layout.blocks
        let pane = panes.count > 1 ? String(localized: " · \((panes.firstIndex(of: blockID) ?? 0) + 1)/\(panes.count)") : ""
        return place.session.label + pane
    }

    private var slide: AnyTransition {
        .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading),
            removal: .move(edge: forward ? .leading : .trailing)
        )
    }

    /// A pane of the shown window: its page, active when shown; a spinner until the server
    /// lists the block.
    @ViewBuilder private func paneContent(_ id: BlockID) -> some View {
        if let info = server.blocks.first(where: { $0.id == id }) ?? (id == initial.id ? initial : nil) {
            page(info, isActive: id == blockID)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// One block's page; in a canvas or carousel only the shown pane's page is active.
    private func page(_ info: BlockInfo, isActive: Bool) -> some View {
        TerminalPage(
            server: server, block: info, opensKeyboard: opensKeyboard, isActive: isActive,
            bottomBar: showsTaskbar ? WindowTaskbar.height + Self.taskbarGap : 0,
            onTouch: { [id = info.id] in
                if id != blockID { show(id, keepingKeyboard: hasKeyboard) }
            }
        ) { shown in
            session = shown
            shown.onShowPalette = { openPalette() }
            shown.onShowConnectionInfo = { showsConnectionInfo = true }
            shown.onReopenClosed = { Task { await reopenClosed() } }
            shown.onListCommand = { showList($0) }
            shown.onLayoutCommand = { run($0) }
        } onSwitch: { request, hadKeyboard in
            switchBlock(request, keepingKeyboard: hadKeyboard)
        }
    }

    /// The session and window showing the block; nil when detached.
    private var place: (session: SessionView, window: WindowView)? {
        server.place(of: blockID)
    }

    /// What switching moves through: the window's panes, else the detached blocks.
    private var switchIDs: [BlockID] {
        if let place { return place.window.layout.blocks }
        return server.detachedBlocks.map(\.id)
    }

    /// Every block in one order, for the direction pages slide: sessions, windows and panes
    /// as the server orders them, then detached blocks.
    private var orderedIDs: [BlockID] {
        server.sessions.flatMap { $0.windows.flatMap(\.layout.blocks) } + server.detachedBlocks.map(\.id)
    }

    private var hasKeyboard: Bool { session?.hasKeyboard?() ?? false }

    private var hasActionError: Binding<Bool> {
        Binding { actionError != nil } set: { if !$0 { actionError = nil } }
    }

    // MARK: Commands

    private var commands: [PaletteCommand] {
        let session = session
        var list: [PaletteCommand] = [
            PaletteCommand(id: "terminal.new", title: String(localized: "New Terminal"), symbol: "plus", keywords: ["create", "shell", "tab"]) {
                Task { await newTerminal() }
            },
            PaletteCommand(id: "terminal.rename", title: String(localized: "Rename Terminal"), symbol: "pencil", keywords: ["name", "title"], run: startRename),
            PaletteCommand(id: "terminal.close", title: String(localized: "Close Terminal"), symbol: "xmark", keywords: ["kill", "end", "quit"]) {
                Task { await close() }
            },
            PaletteCommand(id: "composer.open", title: String(localized: "Compose Input"), symbol: "square.and.pencil", keywords: ["composer", "message", "prompt", "write"]) {
                session?.isComposing = true
            },
            PaletteCommand(id: "insert.photo", title: String(localized: "Insert Photo…"), symbol: "photo", keywords: ["upload", "image", "picture", "screenshot"]) {
                session?.insertSource = .photos
            },
            PaletteCommand(id: "insert.file", title: String(localized: "Insert File…"), symbol: "doc", keywords: ["upload", "document", "path"]) {
                session?.insertSource = .files
            },
            PaletteCommand(id: "keyboard.show", title: String(localized: "Show Keyboard"), symbol: "keyboard", keywords: ["type"]) {
                session?.isComposing = false
                session?.showKeyboard?()
            },
            PaletteCommand(id: "find", title: String(localized: "Find…"), symbol: "magnifyingglass", shortcut: "⌘F", keywords: ["search", "history", "scrollback", "grep"]) {
                session?.perform?(.find)
            },
            PaletteCommand(id: "prompt.previous", title: String(localized: "Jump to Previous Prompt"), symbol: "chevron.up", shortcut: "⌘↑", keywords: ["scroll", "command", "history"]) {
                session?.perform?(.previousPrompt)
            },
            PaletteCommand(id: "prompt.next", title: String(localized: "Jump to Next Prompt"), symbol: "chevron.down", shortcut: "⌘↓", keywords: ["scroll", "command", "history"]) {
                session?.perform?(.nextPrompt)
            },
            PaletteCommand(id: "scroll.top", title: String(localized: "Scroll to Top"), symbol: "arrow.up.to.line", shortcut: "⌘↖", keywords: ["history", "start"]) {
                session?.perform?(.top)
            },
            PaletteCommand(id: "scroll.bottom", title: String(localized: "Scroll to Bottom"), symbol: "arrow.down.to.line", shortcut: "⌘↘", keywords: ["live", "end", "latest"]) {
                session?.perform?(.bottom)
            },
            PaletteCommand(id: "font.increase", title: String(localized: "Increase Font Size"), symbol: "textformat.size.larger", shortcut: "⌘+", keywords: ["bigger", "zoom in", "text"]) {
                settings.fontSize = min(settings.fontSize + 1, Double(TerminalFont.sizes.upperBound))
            },
            PaletteCommand(id: "font.decrease", title: String(localized: "Decrease Font Size"), symbol: "textformat.size.smaller", shortcut: "⌘-", keywords: ["smaller", "zoom out", "text"]) {
                settings.fontSize = max(settings.fontSize - 1, Double(TerminalFont.sizes.lowerBound))
            },
            PaletteCommand(id: "font.reset", title: String(localized: "Reset Font Size"), symbol: "textformat.size", shortcut: "⌘0", keywords: ["zoom", "text", "default"]) {
                settings.fontSize = Double(TerminalUIView.defaultFontSize)
            },
            PaletteCommand(id: "theme.change", title: String(localized: "Change Theme…"), symbol: "paintpalette", keywords: ["colors", "palette", "appearance", "dark", "light"], page: .themes),
            PaletteCommand(id: "pane.back", title: String(localized: "Go Back"), symbol: "chevron.backward", shortcut: "⌘⌥[", keywords: ["previous", "history", "last"]) {
                run(.back)
            },
            PaletteCommand(id: "pane.forward", title: String(localized: "Go Forward"), symbol: "chevron.forward", shortcut: "⌘⌥]", keywords: ["next", "history"]) {
                run(.forward)
            },
            PaletteCommand(id: "windows.overview", title: String(localized: "Show All Windows"), symbol: "square.grid.2x2", keywords: ["overview", "tabs", "sessions", "expose"]) {
                showsOverview = true
            },
            PaletteCommand(id: "list.activity", title: String(localized: "Toggle Activity"), symbol: "eye", shortcut: "⌘⇧A", keywords: ["eye", "filter", "working", "status", "list"]) {
                showList(.toggleActivity)
            },
            PaletteCommand(id: "list.search", title: String(localized: "Focus Search"), symbol: "magnifyingglass", shortcut: "⌘⇧F", keywords: ["find", "filter", "terminals", "list"]) {
                showList(.focusSearch)
            },
            PaletteCommand(id: "settings.open", title: String(localized: "Settings…"), symbol: "gear", keywords: ["preferences", "options"]) {
                showsSettings = true
            },
        ]
        for port in block.ports {
            list.append(portCommand(port, host: nil))
        }
        list.append(PaletteCommand(id: "port.forward", title: String(localized: "Forward Port…"), symbol: "arrow.left.arrow.right", keywords: ["localhost", "browser", "server", "web", "tunnel"], page: .forwardPort))
        list.append(PaletteCommand(id: "connection.info", title: String(localized: "Connection Info"), symbol: "antenna.radiowaves.left.and.right", keywords: ["latency", "ping", "round trip", "network", "diagnostics", "server"]) {
            showsConnectionInfo = true
        })
        if server.canUndoClose {
            list.insert(
                PaletteCommand(id: "terminal.reopen", title: String(localized: "Reopen Closed Terminal"), symbol: "arrow.uturn.backward", shortcut: "⌘⇧T", keywords: ["undo", "restore", "closed"]) {
                    Task { await reopenClosed() }
                },
                at: 1
            )
        }
        if let place {
            list.insert(contentsOf: [
                PaletteCommand(id: "pane.split.right", title: String(localized: "Split Right"), symbol: "rectangle.split.2x1", shortcut: "⌘D", keywords: ["pane", "vertical", "side"]) {
                    run(.splitRight)
                },
                PaletteCommand(id: "pane.split.down", title: String(localized: "Split Down"), symbol: "rectangle.split.1x2", shortcut: "⌘⇧D", keywords: ["pane", "horizontal", "below"]) {
                    run(.splitDown)
                },
                PaletteCommand(id: "window.new", title: String(localized: "New Window"), symbol: "macwindow.badge.plus", shortcut: "⌘T", keywords: ["tab", "create"]) {
                    run(.newWindow)
                },
                PaletteCommand(id: "window.rename", title: String(localized: "Rename Window"), symbol: "pencil", keywords: ["tab", "label", "name"]) {
                    startRenameWindow(place.window)
                },
                PaletteCommand(id: "window.close", title: String(localized: "Close Window"), symbol: "xmark.rectangle", keywords: ["tab", "kill"]) {
                    Task { await closeWindow(place.window) }
                },
                PaletteCommand(id: "pane.detach", title: String(localized: "Detach Pane"), symbol: "rectangle.portrait.and.arrow.right", keywords: ["move", "out", "window"]) {
                    Task { await detach(blockID) }
                },
            ], at: 1)
            if place.window.layout.blocks.count > 1 {
                list.insert(
                    PaletteCommand(id: "pane.balance", title: String(localized: "Balance Panes"), symbol: "square.split.2x2", keywords: ["even", "equal", "sizes", "splits"]) {
                        Task { await balance(place) }
                    },
                    at: 1
                )
                if canvas != nil {
                    list.insert(
                        PaletteCommand(id: "pane.zoom", title: place.window.zoomedBlock == nil ? String(localized: "Zoom Pane") : String(localized: "Restore Layout"), symbol: "arrow.up.left.and.arrow.down.right", shortcut: "⌘⇧↩", keywords: ["maximize", "fullscreen", "unzoom"]) {
                            run(.toggleZoom)
                        },
                        at: 1
                    )
                }
                let moves: [(FocusDirection, String, String, String)] = [
                    (.left, String(localized: "Pane on the Left"), "arrow.left.square", "⌘⌥←"),
                    (.right, String(localized: "Pane on the Right"), "arrow.right.square", "⌘⌥→"),
                    (.up, String(localized: "Pane Above"), "arrow.up.square", "⌘⌥↑"),
                    (.down, String(localized: "Pane Below"), "arrow.down.square", "⌘⌥↓"),
                ]
                for (direction, title, symbol, shortcut) in moves where place.window.layout.neighbour(of: blockID, toward: direction) != nil {
                    list.append(PaletteCommand(id: "pane.focus.\(direction.rawValue)", title: title, symbol: symbol, shortcut: shortcut, keywords: ["focus", "pane", "move", "go"]) {
                        run(.focus(direction))
                    })
                }
            }
            if place.session.windows.count > 1 {
                list.insert(contentsOf: [
                    PaletteCommand(id: "window.previous", title: String(localized: "Previous Window"), symbol: "chevron.left.2", shortcut: "⌘⇧[", keywords: ["tab", "switch"]) {
                        run(.previousWindow)
                    },
                    PaletteCommand(id: "window.next", title: String(localized: "Next Window"), symbol: "chevron.right.2", shortcut: "⌘⇧]", keywords: ["tab", "switch"]) {
                        run(.nextWindow)
                    },
                ], at: 1)
            }
        }
        if switchIDs.count > 1 {
            list.insert(contentsOf: [
                PaletteCommand(id: "terminal.previous", title: place == nil ? String(localized: "Previous Terminal") : String(localized: "Previous Pane"), symbol: "chevron.left", shortcut: "⌘[", keywords: ["switch", "tab", "pane"]) {
                    switchBlock(.offset(-1), keepingKeyboard: false)
                },
                PaletteCommand(id: "terminal.next", title: place == nil ? String(localized: "Next Terminal") : String(localized: "Next Pane"), symbol: "chevron.right", shortcut: "⌘]", keywords: ["switch", "tab", "pane"]) {
                    switchBlock(.offset(1), keepingKeyboard: false)
                },
            ], at: 1)
        }
        return list
    }

    // MARK: Actions

    /// Shows the window position hint (fading and growing in) for 1.1 s, then takes it
    /// away the same way.
    private func flashPositionHint() {
        positionHint?.cancel()
        withAnimation(Motion.fading(.easeOut(duration: 0.25))) { showsPositionHint = true }
        positionHint = Task {
            try? await Task.sleep(for: .milliseconds(1100))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.fading(.easeOut(duration: 0.25))) { showsPositionHint = false }
        }
    }

    private func perform(_ action: TerminalTitleAction) {
        switch action {
        case let .show(id): show(id, keepingKeyboard: hasKeyboard)
        case .newWindow: run(.newWindow)
        case .overview: showsOverview = true
        }
    }

    private func perform(_ action: TerminalMenuAction) {
        switch action {
        case .splitRight: run(.splitRight)
        case .splitDown: run(.splitDown)
        case .closePane, .closeTerminal: Task { await close() }
        case .newWindow: run(.newWindow)
        case .renameWindow:
            if let place { startRenameWindow(place.window) }
        case let .moveWindow(step): Task { await moveWindow(by: step) }
        case .markUnread: server.markUnread(blockID)
        case .closeWindow:
            if let place { Task { await closeWindow(place.window) } }
        case .renameTerminal: startRename()
        case .compose: session?.isComposing = true
        case .insertPhoto: session?.insertSource = .photos
        case .insertFile: session?.insertSource = .files
        case .find: session?.perform?(.find)
        case let .openPort(port): session?.onOpenPort?(port, nil)
        case .showKeyboard:
            session?.isComposing = false
            session?.showKeyboard?()
        case .settings: showsSettings = true
        case .renameSession:
            newSessionLabel = place?.session.label ?? ""
            isRenamingSession = true
        case .closeSession: isConfirmingCloseSession = true
        }
    }

    /// Moves the shown window `step` places along the session's windows.
    private func moveWindow(by step: Int) async {
        guard let place, let index = place.session.windows.firstIndex(where: { $0.id == place.window.id }) else { return }
        let windows = place.session.windows
        let target = index + step
        guard windows.indices.contains(target) else { return }
        // Before the window that will follow it; nil: to the end.
        let before: WindowID? = step < 0 ? windows[target].id : (target + 1 < windows.count ? windows[target + 1].id : nil)
        do {
            try await server.moveWindow(place.window.id, in: place.session.id, before: before)
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func renameSession() async {
        guard let place else { return }
        do {
            try await server.renameSession(place.session.id, to: newSessionLabel.trimmingCharacters(in: .whitespaces))
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func closeSession() async {
        guard let place else { return }
        do {
            try await server.destroySession(place.session.id)
            dismiss()
        } catch {
            actionError = error.localizedDescription
        }
    }

    /// Returns to the server list, which runs `command`.
    private func showList(_ command: ListCommand) {
        server.requestList(command)
        dismiss()
    }

    private func openPalette() {
        guard !showsPalette else { return }
        paletteTookKeyboard = hasKeyboard
        showsPalette = true
    }

    /// Takes the palette card away, then runs the command chosen in it. With nothing
    /// chosen, the keyboard comes back if the palette took it.
    private func closePalette() {
        showsPalette = false
        if pendingCommand == nil, paletteTookKeyboard { session?.showKeyboard?() }
        runPendingCommand()
    }

    private func runPendingCommand() {
        let command = pendingCommand
        pendingCommand = nil
        command?.run()
    }

    private func switchBlock(_ request: BlockSwitch, keepingKeyboard: Bool) {
        let ids = switchIDs
        guard ids.count > 1 else { return }
        let target: BlockID
        switch request {
        case let .offset(step):
            let current = ids.firstIndex(of: blockID) ?? 0
            target = ids[((current + step) % ids.count + ids.count) % ids.count]
        case let .index(index):
            target = ids[min(index, ids.count - 1)]
        }
        show(target, keepingKeyboard: keepingKeyboard)
    }

    private func show(_ id: BlockID, keepingKeyboard: Bool) {
        guard id != blockID else { return }
        let ids = orderedIDs
        forward = (ids.firstIndex(of: id) ?? 0) > (ids.firstIndex(of: blockID) ?? 0)
        opensKeyboard = keepingKeyboard
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(Motion.fading(Motion.screen)) { blockID = id }
        // The window's focus follows, for other devices and for coming back.
        Task { try? await server.focus(id) }
    }

    private func run(_ command: LayoutCommand) {
        switch command {
        case .splitRight: Task { await split(.horizontal) }
        case .splitDown: Task { await split(.vertical) }
        case .newWindow:
            Task {
                if place == nil {
                    await newTerminal()
                } else {
                    await newWindow()
                }
            }
        case .previousWindow: stepWindow(-1)
        case .nextWindow: stepWindow(1)
        case .focus(let direction):
            guard let next = place?.window.layout.neighbour(of: blockID, toward: direction) else { return }
            show(next, keepingKeyboard: hasKeyboard)
        case .toggleZoom:
            guard canvas != nil, place?.window.layout.blocks.count ?? 0 > 1 else { return }
            Task { await toggleZoom(blockID) }
        case .back:
            guard let id = history.back(exists) else { return UINotificationFeedbackGenerator().notificationOccurred(.warning) }
            show(id, keepingKeyboard: hasKeyboard)
        case .forward:
            guard let id = history.forward(exists) else { return UINotificationFeedbackGenerator().notificationOccurred(.warning) }
            show(id, keepingKeyboard: hasKeyboard)
        }
    }

    private func exists(_ id: BlockID) -> Bool {
        id != blockID && server.blocks.contains { $0.id == id && $0.state != .exited }
    }

    private func perform(_ action: PaneAction) {
        switch action {
        case .focus(let id): show(id, keepingKeyboard: hasKeyboard)
        case .split(let id, let direction): Task { await split(direction, from: id) }
        case .toggleZoom(let id): Task { await toggleZoom(id) }
        case .detach(let id): Task { await detach(id) }
        case .close(let id): Task { await close(id) }
        case .drop(let dragged, let target, let zone): Task { await drop(dragged, onto: target, zone) }
        }
    }

    private func toggleZoom(_ id: BlockID) async {
        do {
            try await server.zoom(id)
            show(id, keepingKeyboard: hasKeyboard)
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func balance(_ place: (session: SessionView, window: WindowView)) async {
        do {
            try await server.balance(place.window.id, in: place.session.id)
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func resize(_ divider: LayoutDivider, to ratio: Double, in session: SessionID) async {
        do {
            try await server.resize(divider, to: ratio, in: session)
        } catch {
            actionError = error.localizedDescription
        }
    }

    /// The center swaps the two panes; an edge moves the dragged pane beside the target.
    private func drop(_ dragged: BlockID, onto target: BlockID, _ zone: PaneDropZone) async {
        do {
            switch zone {
            case .swap: try await server.swap(dragged, with: target)
            case .left: try await server.move(dragged, beside: target, .horizontal, side: .before)
            case .right: try await server.move(dragged, beside: target, .horizontal, side: .after)
            case .top: try await server.move(dragged, beside: target, .vertical, side: .before)
            case .bottom: try await server.move(dragged, beside: target, .vertical, side: .after)
            }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } catch {
            actionError = error.localizedDescription
        }
    }

    /// The previous (-1) or next (+1) window's focused pane; the previous or next terminal
    /// for a detached block.
    private func stepWindow(_ step: Int) {
        guard let place else {
            switchBlock(.offset(step), keepingKeyboard: hasKeyboard)
            return
        }
        let windows = place.session.windows
        guard windows.count > 1, let index = windows.firstIndex(where: { $0.id == place.window.id }) else { return }
        let target = windows[((index + step) % windows.count + windows.count) % windows.count]
        show(target.focusedBlock, keepingKeyboard: hasKeyboard)
    }

    private func split(_ direction: SplitDirection, from id: BlockID? = nil) async {
        guard place != nil else { return }
        do {
            let created = try await server.split(id ?? blockID, direction)
            show(created.id, keepingKeyboard: hasKeyboard)
            await evenOut(server.place(of: created.id)?.window.id)
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func newWindow() async {
        guard let place else { return }
        do {
            let created = try await server.newWindow(in: place.session.id, cwd: server.directory(of: blockID))
            show(created.id, keepingKeyboard: hasKeyboard)
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func startRenameWindow(_ window: WindowView) {
        renamingWindow = window
        newWindowLabel = window.label
        isRenamingWindow = true
    }

    private func renameWindow() async {
        guard let window = renamingWindow, let session = server.sessions.first(where: { $0.window(of: window.focusedBlock) != nil }) else { return }
        renamingWindow = nil
        do {
            try await server.renameWindow(window.id, in: session.id, to: newWindowLabel.trimmingCharacters(in: .whitespaces))
        } catch {
            actionError = error.localizedDescription
        }
    }

    /// Closes a window and its panes; shows the window that becomes active, else leaves.
    private func closeWindow(_ window: WindowView) async {
        guard let session = server.sessions.first(where: { $0.windows.contains { $0.id == window.id } }) else { return }
        let showing = window.layout.blocks.contains(blockID)
        do {
            try await server.closeWindow(window.id, in: session.id)
            guard showing else { return }
            let remaining = server.sessions.first { $0.id == session.id }
            if let active = remaining?.windows.first(where: { $0.isActive }) ?? remaining?.windows.first {
                show(active.focusedBlock, keepingKeyboard: false)
            } else {
                dismiss()
            }
        } catch {
            actionError = error.localizedDescription
        }
    }

    /// Takes the pane out of its window. The screen stays on the shown block, detached
    /// when it was the one.
    private func detach(_ id: BlockID) async {
        do {
            try await server.detach(id)
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func startRename() {
        newName = block.name
        isRenaming = true
    }

    private func rename() async {
        do {
            try await server.renameBlock(blockID, to: newName.trimmingCharacters(in: .whitespaces))
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func reopenClosed() async {
        do {
            let info = try await server.undoClose()
            show(info.id, keepingKeyboard: session?.hasKeyboard?() ?? false)
        } catch let ClientError.server(error) where error.code == .notFound {
            actionError = String(localized: "No closed terminal to reopen.")
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func newTerminal() async {
        do {
            let created = try await server.createBlock()
            show(created.id, keepingKeyboard: session?.hasKeyboard?() ?? false)
        } catch {
            actionError = error.localizedDescription
        }
    }

    /// Closes a block. Closing the shown one shows its neighbour: the next pane, else the
    /// next window's focused pane, else the next detached block; leaves when nothing is
    /// left.
    private func close(_ id: BlockID? = nil) async {
        let closing = id ?? blockID
        let window = server.place(of: closing)?.window.id
        guard closing == blockID else {
            do {
                try await server.closeBlock(closing)
                await evenOut(window)
            } catch {
                actionError = error.localizedDescription
            }
            return
        }
        let ids = switchIDs
        var neighbour = ids.count > 1 ? ids[((ids.firstIndex(of: closing) ?? 0) + 1) % ids.count] : nil
        if neighbour == nil, let place, place.session.windows.count > 1,
           let index = place.session.windows.firstIndex(where: { $0.id == place.window.id }) {
            let windows = place.session.windows
            neighbour = windows[index + 1 < windows.count ? index + 1 : index - 1].focusedBlock
        }
        do {
            try await server.closeBlock(closing)
            await evenOut(window)
            if let neighbour, neighbour != closing {
                show(neighbour, keepingKeyboard: false)
            } else {
                dismiss()
            }
        } catch {
            actionError = error.localizedDescription
        }
    }

    /// With Even Out Panes, gives `window`'s panes equal shares after one opened or
    /// closed; dividers dragged by hand stay put. Nothing for a window that is gone.
    private func evenOut(_ window: WindowID?) async {
        guard settings.evensOutPanes, let window,
              let session = server.sessions.first(where: { $0.windows.contains { $0.id == window } }),
              session.windows.first(where: { $0.id == window })?.layout.blocks.count ?? 0 > 1 else { return }
        try? await server.balance(window, in: session.id, keepingResized: true)
    }

    private func portCommand(_ port: UInt16, host: String?) -> PaletteCommand {
        let session = session
        let name = ForwardTarget(host: host, port: port).name
        return PaletteCommand(id: "port.\(name)", title: String(localized: "Open Port \(name)"), symbol: "globe", keywords: ["localhost", "browser", "forward", "server", "web"]) {
            session?.onOpenPort?(port, host)
        }
    }

    /// "Session › Window" for a block in a window, for palette rows.
    private func context(of id: BlockID) -> String? {
        guard let place = server.place(of: id) else { return nil }
        let window = place.window.label.isEmpty ? nil : place.window.label
        return [place.session.label, window].compactMap { $0 }.joined(separator: " › ")
    }

    private func name(of id: BlockID) -> String {
        let name = server.blocks.first { $0.id == id }?.displayName(preferringGenerated: settings.prefersGeneratedTitles) ?? ""
        return name.isEmpty ? String(localized: "Terminal") : name
    }
}
