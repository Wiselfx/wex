import AppIntents
import Foundation
import Observation

/// Hands shortcut requests to the interface. App intents run in the app's process and set
/// `pending`; the host list shows the host, and its block list opens the terminal.
@MainActor
@Observable
final class IntentRouter {
    static let shared = IntentRouter()

    var pending: TerminalRequest?

    private init() {}

    /// Queues a terminal on `host` (default: the first saved one).
    func open(host: HostEntity?, folder: String?, command: String?) throws {
        let hosts = HostStore().hosts
        guard let id = host?.id ?? hosts.first?.id, hosts.contains(where: { $0.id == id }) else {
            throw IntentError.noServer
        }
        let folder = folder?.trimmingCharacters(in: .whitespacesAndNewlines)
        let command = command?.trimmingCharacters(in: .newlines)
        pending = TerminalRequest(
            host: id,
            folder: folder?.isEmpty == false ? folder : nil,
            command: command?.isEmpty == false ? command : nil
        )
    }
}

enum IntentError: Error, CustomLocalizedStringResourceConvertible {
    case noServer

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noServer: "No saved Wex server. Add one in the app first."
        }
    }
}
