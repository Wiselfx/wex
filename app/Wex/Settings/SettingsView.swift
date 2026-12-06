import Ghostty
import SwiftUI

struct SettingsView: View {
    @Environment(TerminalSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @AppStorage(LinkPolicy.appLinksKey) private var appLinks = LinkPolicy.appLinks
    @State private var query = ""

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                if shows(.appearance) {
                    Section {
                        Picker("Color Scheme", selection: $settings.colorScheme) {
                            Text("System").tag(AppColorScheme.system)
                            Text("Light").tag(AppColorScheme.light)
                            Text("Dark").tag(AppColorScheme.dark)
                        }
                        .pickerStyle(.segmented)
                        Toggle("Tint with Theme", isOn: $settings.tintsWithTheme)
                        Picker("Animation", selection: $settings.animationStyle) {
                            Text("Snappy").tag(AnimationStyle.snappy)
                            Text("Natural").tag(AnimationStyle.natural)
                            Text("Off").tag(AnimationStyle.off)
                        }
                    } header: {
                        Text("Appearance")
                    } footer: {
                        Text("Tint with Theme: buttons and controls take the terminal theme's cursor color. Animation: how panes, pages and banners move, open and close; Off shows changes at once. Reduce Motion in the system's settings turns movement into fades.")
                    }
                }

                if shows(.font) {
                    Section {
                        Picker("Font", selection: $settings.fontFamily) {
                            ForEach(TerminalFontFamily.allCases) { family in
                                Text(family.name).tag(family)
                            }
                        }
                        Stepper(value: $settings.fontSize, in: Double(TerminalFont.sizes.lowerBound)...Double(TerminalFont.sizes.upperBound), step: 1) {
                            LabeledContent("Size", value: settings.fontSize, format: .number)
                        }
                        FontSample(font: settings.font)
                    } header: {
                        Text("Font")
                    } footer: {
                        Text("Pinching a terminal also changes the size.")
                    }
                }

                if shows(.theme) {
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

                if shows(.cursor) {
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

                if shows(.scrolling) {
                    Section {
                        Toggle("Smooth Scrolling", isOn: $settings.smoothScrolling)
                        Toggle("Copy on Selection", isOn: $settings.copiesOnSelect)
                    } header: {
                        Text("Scrolling and Selection")
                    } footer: {
                        Text("Smooth scrolling moves history by pixels instead of whole lines. Full-screen programs always scroll by lines.")
                    }
                }

                if shows(.links) {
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
                    } footer: {
                        Text("What a program in a terminal reports: waiting for input, failed, done, working. Each can show in lists, notify, count in the app icon badge and play a sound.")
                    }
                }

                if shows(.about) {
                    Section("About") {
                        LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                        NavigationLink("Licenses") { LicensesView() }
                    }
                }
            }
            .overlay {
                if !query.isEmpty, !SettingsTopic.allCases.contains(where: { $0.matches(query) }) {
                    ContentUnavailableView.search(text: query)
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
