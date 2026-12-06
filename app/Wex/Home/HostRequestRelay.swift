import SwiftUI
import WexProtocol

/// Watches one server for what asks the list to act: a shortcut for a terminal on it, a
/// `wex focus`, a command from a terminal's palette. It draws nothing. Every saved server
/// has one, shown or not, so a request is never lost to scrolling or filtering.
struct HostRequestRelay: View {
    let host: SavedHost
    let session: ServerSession
    let commands: HomeCommands
    /// Runs a palette command once no terminal covers the list.
    let run: (ListCommand) -> Void

    /// A command from the terminal's palette, held while a terminal is open.
    @State private var pendingCommand: ListCommand?

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: IntentRouter.shared.pending, initial: true) { openRequestedTerminal() }
            .onChange(of: session.state.isConnected) { openRequestedTerminal() }
            .onChange(of: session.listRequest) { _, request in
                pendingCommand = request?.command
                runPendingCommand()
            }
            .onChange(of: commands.openTerminal) { runPendingCommand() }
            .onChange(of: session.focusRequest) { _, request in
                // With a terminal open, its screen switches blocks itself.
                guard commands.openTerminal == nil, let request,
                      let block = session.blocks.first(where: { $0.id == request.block })
                else { return }
                commands.open(block, on: session)
            }
    }

    private func runPendingCommand() {
        guard commands.openTerminal == nil, let command = pendingCommand else { return }
        pendingCommand = nil
        run(command)
    }

    /// Opens the terminal a shortcut asked for on this server, once connected.
    private func openRequestedTerminal() {
        guard session.state.isConnected, let request = IntentRouter.shared.take(for: host.id) else { return }
        if let block = request.block {
            session.requestFocus(block)
        } else {
            commands.start(request, on: session)
        }
    }
}
