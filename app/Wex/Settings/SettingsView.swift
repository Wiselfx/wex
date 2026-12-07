import Ghostty
import SwiftUI

/// Settings as a hub: grouped rows, each opening a page. Searching lists the matching
/// sections on one page instead.
struct SettingsView: View {
    @Environment(TerminalSettings.self) private var settings
    @Environment(Tailnet.self) private var tailnet
    @Environment(ServerHub.self) private var servers
    @State private var copiedDebugInfo = 0
    @Environment(\.dismiss) private var dismiss
    @AppStorage(LinkPolicy.appLinksKey) private var appLinks = LinkPolicy.appLinks
    @State private var query = ""

    var body: some View {
        NavigationStack {
            Group {
                if query.isEmpty {
                    hub
                } else {
                    results
                }
            }
            .searchable(text: $query, prompt: "Search Settings")
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var hub: some View {
        List {
            Section {
                NavigationLink {
                    TailnetView(embedded: true)
                } label: {
                    SettingsRow(title: "Tailnet", systemImage: "network", color: .blue, value: tailnet.state.isRunning ? String(localized: "Connected") : nil)
                }
            }
            Section {
                NavigationLink {
                    page("Interface") {
                        appearanceSection
                        panesSection
                        closingSection
                    }
                } label: {
                    SettingsRow(title: "Interface", systemImage: "circle.lefthalf.filled", color: .indigo, value: colorSchemeName)
                }
                NavigationLink {
                    page("Themes") { themeSection }
                } label: {
                    SettingsRow(title: "Themes", systemImage: "paintpalette", color: .purple, value: settings.darkTheme)
                }
            }
            Section {
                NavigationLink {
                    page("Terminal") {
                        fontSection
                        cursorSection
                        titlesSection
                        scrollingSection
                        linksSection
                    }
                } label: {
                    SettingsRow(title: "Terminal", systemImage: "apple.terminal", color: .gray, value: nil)
                }
                NavigationLink {
                    KeyboardSettingsView()
                } label: {
                    SettingsRow(title: "Keyboard", systemImage: "keyboard", color: .gray, value: nil)
                }
            }
            Section {
                NavigationLink {
                    ActivitySettingsView()
                } label: {
                    SettingsRow(title: "Activity and Notifications", systemImage: "bell.badge", color: .red, value: nil)
                }
            }
            Section {
                NavigationLink {
                    page("About") { aboutSection }
                } label: {
                    SettingsRow(title: "About", systemImage: "info", color: .gray, value: version)
                }
            }
        }
    }

    /// Every matching section on one page.
    private var results: some View {
        Form {
            if shows(.appearance) { appearanceSection }
            if shows(.panes) { panesSection }
            if shows(.closing) { closingSection }
            if shows(.font) { fontSection }
            if shows(.theme) { themeSection }
            if shows(.cursor) { cursorSection }
            if shows(.titles) { titlesSection }
            if shows(.scrolling) { scrollingSection }
            if shows(.links) { linksSection }
            if shows(.keyboard) {
                Section {
                    NavigationLink {
                        KeyboardSettingsView()
                    } label: {
                        Label("Keyboard", systemImage: "keyboard")
                    }
                }
            }
            if shows(.activity) {
                Section {
                    NavigationLink {
                        ActivitySettingsView()
                    } label: {
                        Label("Activity and Notifications", systemImage: "bell")
                    }
                }
            }
            if shows(.about) { aboutSection }
        }
        .overlay {
            if !SettingsTopic.allCases.contains(where: { $0.matches(query) }) {
                ContentUnavailableView.search(text: query)
            }
        }
    }

    private func page(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        Form { content() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }

    private var colorSchemeName: String {
        switch settings.colorScheme {
        case .system: String(localized: "System")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    // MARK: Sections

    @ViewBuilder private var appearanceSection: some View {
        @Bindable var settings = settings
        Section {
            Picker("Color Scheme", selection: $settings.colorScheme) {
                Text("System").tag(AppColorScheme.system)
                Text("Light").tag(AppColorScheme.light)
                Text("Dark").tag(AppColorScheme.dark)
            }
            .pickerStyle(.segmented)
            Toggle("Tint with Theme", isOn: $settings.tintsWithTheme)
            Toggle("Match Program Backgrounds", isOn: $settings.matchesProgramBackgrounds)
            Toggle("Hide Status Bar", isOn: $settings.hidesStatusBar)
            Picker("Animation", selection: $settings.animationStyle) {
                Text("Snappy").tag(AnimationStyle.snappy)
                Text("Natural").tag(AnimationStyle.natural)
                Text("Off").tag(AnimationStyle.off)
            }
        } header: {
            Text("Appearance")
        } footer: {
            Text("Tint with Theme: buttons and controls take the terminal theme's cursor color. Match Program Backgrounds: the screen around a terminal takes the background a full-screen program, such as an editor, paints. Hide Status Bar: over terminals, the clock and signal give their rows to the terminal. Animation: how panes, pages and banners move, open and close; Off shows changes at once. Reduce Motion in the system's settings turns movement into fades.")
        }
    }

    @ViewBuilder private var titlesSection: some View {
        @Bindable var settings = settings
        Section {
            Toggle("Prefer Generated Titles", isOn: $settings.prefersGeneratedTitles)
        } header: {
            Text("Titles")
        } footer: {
            Text("Terminals are called by their program and its directory instead of the title a shell's prompt sets. Titles programs set for themselves, and names given to terminals, still show.")
        }
    }

    @ViewBuilder private var panesSection: some View {
        @Bindable var settings = settings
        Section {
            Toggle("Even Out Panes", isOn: $settings.evensOutPanes)
        } header: {
            Text("Panes")
        } footer: {
            Text("A window's panes get equal shares when one opens or closes. Dividers dragged by hand stay put.")
        }
    }

    @ViewBuilder private var closingSection: some View {
        @Bindable var settings = settings
        Section {
            Stepper(value: $settings.undoCloseSeconds, in: TerminalSettings.undoCloseRange, step: 10) {
                LabeledContent("Undo Length") {
                    if settings.undoCloseSeconds == 0 {
                        Text("Off")
                    } else {
                        Text(Duration.seconds(settings.undoCloseSeconds), format: Duration.UnitsFormatStyle.units(allowed: [.minutes, .seconds], width: .narrow))
                    }
                }
            }
        } header: {
            Text("Closing")
        } footer: {
            Text("How long the server keeps a closed terminal for Undo Close and Reopen Closed Terminal. Off keeps none and shows no notice. The notice itself stays a few seconds.")
        }
    }

    @ViewBuilder private var fontSection: some View {
        @Bindable var settings = settings
        Section {
            Picker("Font", selection: $settings.fontFamily) {
                ForEach(TerminalFontFamily.allCases) { family in
                    Text(family.name).tag(family)
                }
            }
            Stepper(value: $settings.fontSize, in: Double(TerminalFont.sizes.lowerBound)...Double(TerminalFont.sizes.upperBound), step: 1) {
                LabeledContent("Size", value: settings.fontSize, format: .number)
            }
            if settings.fontSize != Double(TerminalUIView.defaultFontSize) {
                Button("Reset Font Size") {
                    withAnimation(Motion.moving(Motion.state)) {
                        settings.fontSize = Double(TerminalUIView.defaultFontSize)
                    }
                }
            }
            FontSample(font: settings.font)
        } header: {
            Text("Font")
        } footer: {
            Text("Pinching a terminal also changes the size.")
        }
    }

    @ViewBuilder private var themeSection: some View {
        @Bindable var settings = settings
        Section {
            NavigationLink {
                ThemePicker(selection: $settings.darkTheme, dark: true)
            } label: {
                LabeledContent("Dark Appearance") { themeLabel(settings.darkTheme) }
            }
            NavigationLink {
                ThemePicker(selection: $settings.lightTheme, dark: false)
            } label: {
                LabeledContent("Light Appearance") { themeLabel(settings.lightTheme) }
            }
            Toggle("Improve Text Contrast", isOn: $settings.improvesContrast)
            Toggle("Force Theme Palette for Text", isOn: $settings.forcesThemePalette)
        } header: {
            Text("Theme")
        } footer: {
            Text("The terminal uses the theme for the current appearance. Improve Text Contrast: text too close in color to its background is lightened or darkened until legible. Force Theme Palette for Text: programs' own text colors snap to the theme's nearest color.")
        }
    }

    @ViewBuilder private var cursorSection: some View {
        @Bindable var settings = settings
        Section("Cursor") {
            Picker("Style", selection: $settings.cursorStyle) {
                Text("Program's Choice").tag(TerminalPreferences.CursorStyle.program)
                Text("Block").tag(TerminalPreferences.CursorStyle.block)
                Text("Bar").tag(TerminalPreferences.CursorStyle.bar)
                Text("Underline").tag(TerminalPreferences.CursorStyle.underline)
            }
            Picker("Blink", selection: $settings.cursorBlink) {
                Text("Program's Choice").tag(TerminalPreferences.CursorBlink.program)
                Text("On").tag(TerminalPreferences.CursorBlink.on)
                Text("Off").tag(TerminalPreferences.CursorBlink.off)
            }
            Picker("Animation", selection: $settings.cursorMotion) {
                Text("None").tag(CursorMotion.Style.off)
                Text("Glide").tag(CursorMotion.Style.glide)
                Text("Glide with Trail").tag(CursorMotion.Style.trail)
            }
            if settings.cursorBlink != .off {
                Picker("Blink Speed", selection: $settings.cursorBlinkSpeed) {
                    Text("Slow").tag(TerminalPreferences.BlinkSpeed.slow)
                    Text("Normal").tag(TerminalPreferences.BlinkSpeed.normal)
                    Text("Fast").tag(TerminalPreferences.BlinkSpeed.fast)
                }
            }
        }
    }

    @ViewBuilder private var scrollingSection: some View {
        @Bindable var settings = settings
        Section {
            Toggle("Smooth Scrolling", isOn: $settings.smoothScrolling)
            Toggle("Copy on Selection", isOn: $settings.copiesOnSelect)
        } header: {
            Text("Scrolling and Selection")
        } footer: {
            Text("Smooth scrolling moves history by pixels instead of whole lines. Full-screen programs always scroll by lines.")
        }
    }

    @ViewBuilder private var linksSection: some View {
        Section {
            Picker("Links That Open Apps", selection: $appLinks) {
                Text("Ask").tag(LinkPolicy.AppLinks.ask)
                Text("Always Open").tag(LinkPolicy.AppLinks.always)
                Text("Never").tag(LinkPolicy.AppLinks.never)
            }
        } header: {
            Text("Links")
        } footer: {
            Text("Links to the server's localhost open through a forwarded port. Links that open other apps (mail, phone, app schemes): Ask says so before opening, Always Open opens on a tap, Never only copies. Links with invisible characters, without a target, or with javascript: or data: never open.")
        }
    }

    private var aboutSection: some View {
        Section("About") {
            LabeledContent("Version", value: version)
            Button("Copy Debug Info", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = DebugReport.text(servers: Array(servers.sessions.values), tailnet: tailnet, settings: settings)
                copiedDebugInfo += 1
            }
            .sensoryFeedback(.success, trigger: copiedDebugInfo)
            NavigationLink("Licenses") { LicensesView() }
        }
    }
}

extension SettingsView {
    private func shows(_ topic: SettingsTopic) -> Bool {
        topic.matches(query)
    }

    private func themeLabel(_ name: String) -> some View {
        HStack {
            Text(name)
            ThemeSwatch(theme: settings.themes.first { $0.name == name } ?? .wexDark)
        }
    }
}

/// A few lines in the chosen font, on the terminal's background.
private struct FontSample: View {
    let font: TerminalFont

    var body: some View {
        Text(verbatim: "~/wex $ ls -la\n0O 1lI {}[]() -> != \u{F418} \u{E0A0}")
            .font(Font(font.regular as CTFont))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(.black, in: .rect(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}
