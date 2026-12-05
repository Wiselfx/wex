import Ghostty
import SwiftUI
import WexClient

/// Picks the theme for the current appearance.
struct ThemePalettePage: View {
    @Environment(TerminalSettings.self) private var settings
    @Environment(\.colorScheme) private var colorScheme
    @State private var query = ""

    var body: some View {
        List(themes, id: \.name) { theme in
            Button {
                if colorScheme == .dark { settings.darkTheme = theme.name } else { settings.lightTheme = theme.name }
            } label: {
                HStack {
                    ThemeSwatch(theme: theme)
                    Text(theme.name)
                    Spacer()
                    if theme.name == selected {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                            .accessibilityLabel("Current")
                    }
                }
            }
            .foregroundStyle(.primary)
        }
        .searchable(text: $query, prompt: "Search themes")
        .navigationTitle(colorScheme == .dark ? "Dark Theme" : "Light Theme")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var selected: String { colorScheme == .dark ? settings.darkTheme : settings.lightTheme }

    private var themes: [TerminalTheme] {
        guard !query.isEmpty else { return settings.themes }
        return settings.themes
            .compactMap { theme in FuzzyMatch.score(query, in: theme.name).map { ($0, theme) } }
            .sorted { $0.0 > $1.0 }
            .map(\.1)
    }
}
