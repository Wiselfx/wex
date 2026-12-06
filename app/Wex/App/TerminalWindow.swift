import SwiftUI
import WexProtocol

/// A window of its own for one terminal (iPad, Mac): the block's screen on the server's
/// shared connection. Waits while the server connects; says so when the server or the
/// block is gone.
struct TerminalWindow: View {
    static let sceneID = "terminal"
    let target: TerminalWindowTarget?
    @Environment(HostStore.self) private var hosts
    @Environment(ServerHub.self) private var hub

    var body: some View {
        NavigationStack {
            if let target, let host = hosts.hosts.first(where: { $0.id == target.host }), let session = hub.session(for: host) {
                if let block = session.blocks.first(where: { $0.id.rawValue == target.block }) {
                    TerminalScreen(server: session, block: block)
                } else if case .connected = session.state {
                    ContentUnavailableView("Terminal Closed", systemImage: "xmark.circle", description: Text("The terminal is no longer on \(host.name)."))
                } else {
                    ProgressView("Connecting to \(host.name)")
                }
            } else {
                ContentUnavailableView("Server Removed", systemImage: "server.rack", description: Text("The server for this window is no longer saved."))
            }
        }
    }
}
