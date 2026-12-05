import AppIntents

/// Opens a new terminal on a server, optionally in a folder and running a command.
struct NewTerminalIntent: AppIntent {
    static let title: LocalizedStringResource = "New Terminal"
    static let description = IntentDescription("Opens a new terminal on a Wex server. It can start in a folder and type a command into its shell.")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Server", description: "Default: the first saved server.")
    var host: HostEntity?

    @Parameter(title: "Folder", description: "An absolute path or one starting with ~ on the server.")
    var folder: String?

    @Parameter(title: "Command", description: "Typed into the shell, then Return.")
    var command: String?

    static var parameterSummary: some ParameterSummary {
        Summary("New terminal on \(\.$host)") {
            \.$folder
            \.$command
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try IntentRouter.shared.open(host: host, folder: folder, command: command)
        return .result()
    }
}
