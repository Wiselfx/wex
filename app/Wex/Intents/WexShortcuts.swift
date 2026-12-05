import AppIntents

struct WexShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NewTerminalIntent(),
            phrases: ["New terminal in \(.applicationName)", "Open a \(.applicationName) terminal"],
            shortTitle: "New Terminal",
            systemImageName: "apple.terminal"
        )
        AppShortcut(
            intent: RunCommandIntent(),
            phrases: ["Run a command in \(.applicationName)"],
            shortTitle: "Run Command",
            systemImageName: "play.rectangle"
        )
    }
}
