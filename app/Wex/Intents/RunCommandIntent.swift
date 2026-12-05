import AppIntents

/// Opens a new terminal on a server and types a command into its shell.
struct RunCommandIntent: AppIntent {
    static let title: LocalizedStringResource = "Run Command"
    static let description = IntentDescription("Types a command into the shell of a new terminal on a Wex server and shows the terminal.")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Command")
    var command: String

    @Parameter(title: "Server", description: "Default: the first saved server.")
    var host: HostEntity?

    @Parameter(title: "Folder", description: "An absolute path or one starting with ~ on the server.")
    var folder: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Run \(\.$command) on \(\.$host)") {
            \.$folder
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try IntentRouter.shared.open(host: host, folder: folder, command: command)
        return .result()
    }
}
