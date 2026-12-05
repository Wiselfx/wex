import SwiftUI
import UIKit
import WexClient
import WexProtocol

/// The terminal of one block, switchable to the server's other blocks: title menu, two-finger
/// swipe, ⌘[ ⌘], ⌘1 to ⌘9 and the command palette. Pages slide in the direction of travel.
struct TerminalScreen: View {
    private let server: ServerSession
    @Environment(TerminalSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var blockID: BlockID
    @State private var forward = true
    @State private var opensKeyboard = false
    /// The shown page's session.
    @State private var session: TerminalSession?
    @State private var showsPalette = false
    /// Chosen in the palette; runs when its sheet has gone.
    @State private var pendingCommand: PaletteCommand?
    @State private var showsSettings = false
    @State private var isRenaming = false
    @State private var newName = ""
    @State private var actionError: String?
    private let initial: BlockInfo

    init(server: ServerSession, block: BlockInfo) {
        self.server = server
        initial = block
        _blockID = State(initialValue: block.id)
    }

    var body: some View {
        ZStack {
            TerminalPage(server: server, block: block, opensKeyboard: opensKeyboard) { shown in
                session = shown
                shown.onShowPalette = { showsPalette = true }
                shown.onReopenClosed = { Task { await reopenClosed() } }
            } onSwitch: { request, hadKeyboard in
                switchBlock(request, keepingKeyboard: hadKeyboard)
            }
            .id(blockID)
            .transition(.asymmetric(
                insertion: .move(edge: forward ? .trailing : .leading),
                removal: .move(edge: forward ? .leading : .trailing)
            ))
        }
        .clipped()
        .overlay(alignment: .top) {
            UndoCloseBanner(server: server, edge: .top) { reopened in
                show(reopened.id, keepingKeyboard: session?.hasKeyboard?() ?? false)
            } failed: { actionError = $0.localizedDescription }
        }
        .animation(.snappy, value: server.lastClosed)
        .onChange(of: server.focusRequest) { _, request in
            if let request, request.block != blockID {
                show(request.block, keepingKeyboard: session?.hasKeyboard?() ?? false)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Command Palette", systemImage: "command") { showsPalette = true }
            }
        }
        .toolbarTitleMenu {
            if server.blocks.count > 1 {
                Picker("Terminal", selection: selection) {
                    ForEach(server.blocks) { block in
                        Text(Self.name(of: block)).tag(block.id)
                    }
                }
                .pickerStyle(.inline)
            }
            Button("Rename…", systemImage: "pencil", action: startRename)
            Button("Close Terminal", systemImage: "xmark", role: .destructive) { Task { await close() } }
        }
        .sheet(isPresented: $showsPalette, onDismiss: runPendingCommand) {
            CommandPalette(blocks: server.blocks, current: blockID, commands: commands) { id in
                show(id, keepingKeyboard: session?.hasKeyboard?() ?? false)
            } chose: { command in
                pendingCommand = command
            }
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .alert("Rename Terminal", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Rename") { Task { await rename() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("An empty name shows the program's title.")
        }
        .alert("Request Failed", isPresented: hasActionError) {
        } message: {
            Text(actionError ?? "")
        }
    }

    private var block: BlockInfo {
        server.blocks.first { $0.id == blockID } ?? initial
    }

    private var selection: Binding<BlockID> {
        Binding { blockID } set: { show($0, keepingKeyboard: false) }
    }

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
            PaletteCommand(id: "settings.open", title: String(localized: "Settings…"), symbol: "gear", keywords: ["preferences", "options"]) {
                showsSettings = true
            },
        ]
        for port in block.ports {
            list.append(PaletteCommand(id: "port.\(port)", title: String(localized: "Open Port \(String(port))"), symbol: "globe", keywords: ["localhost", "browser", "forward", "server", "web"]) {
                session?.onOpenPort?(port)
            })
        }
        if server.canUndoClose {
            list.insert(
                PaletteCommand(id: "terminal.reopen", title: String(localized: "Reopen Closed Terminal"), symbol: "arrow.uturn.backward", shortcut: "⌘⇧T", keywords: ["undo", "restore", "closed"]) {
                    Task { await reopenClosed() }
                },
                at: 1
            )
        }
        if server.blocks.count > 1 {
            list.insert(contentsOf: [
                PaletteCommand(id: "terminal.previous", title: String(localized: "Previous Terminal"), symbol: "chevron.left", shortcut: "⌘[", keywords: ["switch", "tab"]) {
                    switchBlock(.offset(-1), keepingKeyboard: false)
                },
                PaletteCommand(id: "terminal.next", title: String(localized: "Next Terminal"), symbol: "chevron.right", shortcut: "⌘]", keywords: ["switch", "tab"]) {
                    switchBlock(.offset(1), keepingKeyboard: false)
                },
            ], at: 1)
        }
        return list
    }

    // MARK: Actions

    private func runPendingCommand() {
        let command = pendingCommand
        pendingCommand = nil
        command?.run()
    }

    private func switchBlock(_ request: BlockSwitch, keepingKeyboard: Bool) {
        let ids = server.blocks.map(\.id)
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
        let ids = server.blocks.map(\.id)
        forward = (ids.firstIndex(of: id) ?? 0) > (ids.firstIndex(of: blockID) ?? 0)
        opensKeyboard = keepingKeyboard
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.smooth(duration: 0.3)) { blockID = id }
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

    /// Closes the block and shows its neighbour, or leaves when it was the last.
    private func close() async {
        let closing = blockID
        let ids = server.blocks.map(\.id)
        let neighbour = ids.count > 1 ? ids[((ids.firstIndex(of: closing) ?? 0) + 1) % ids.count] : nil
        do {
            try await server.closeBlock(closing)
            if let neighbour, neighbour != closing {
                show(neighbour, keepingKeyboard: false)
            } else {
                dismiss()
            }
        } catch {
            actionError = error.localizedDescription
        }
    }

    private static func name(of block: BlockInfo) -> String {
        block.displayName.isEmpty ? String(localized: "Terminal") : block.displayName
    }
}
