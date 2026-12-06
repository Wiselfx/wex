import SwiftUI

/// Settings > Keyboard: the software keyboard, hardware key repeat, the key bar and its
/// arrow joystick.
struct KeyboardSettingsView: View {
    @Environment(TerminalSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle("Open Keyboard on Tap", isOn: $settings.opensKeyboardOnTap)
                Toggle("Keep Keyboard Open", isOn: $settings.keepsKeyboardOpen)
                Toggle("Autocorrect", isOn: $settings.autocorrects)
            } header: {
                Text("On-Screen Keyboard")
            } footer: {
                Text("Keep Keyboard Open: returning to a terminal that had the keyboard up shows it again. Autocorrect: the keyboard corrects and predicts words; a correction erases the typed word with Backspace and types the replacement.")
            }

            Section {
                Toggle("Key Repeat", isOn: $settings.hardwareKeyRepeats)
                if settings.hardwareKeyRepeats {
                    Toggle("Repeat Held Letters", isOn: $settings.hardwareRepeatsLetters)
                    TimingRow("Delay Until Repeat", value: $settings.hardwareRepeatDelay, in: 0.15...1.0)
                    TimingRow("Repeat Interval", value: $settings.hardwareRepeatInterval, in: 0.015...0.2)
                }
            } header: {
                Text("Hardware Keyboard")
            } footer: {
                Text("Repeats held arrows, Backspace, Return and Control or Option shortcuts. Repeat Held Letters: letters, digits and punctuation repeat too, instead of showing accented forms; not while an input method composes (Chinese, Japanese, Korean).")
            }

            Section {
                NavigationLink("Layout") { KeyBarLayoutEditor() }
                NavigationLink("Characters") { KeyBarCharactersEditor() }
                NavigationLink("Control Shortcuts") {
                    KeyBarGroupEditor(
                        title: "Control Shortcuts", items: $settings.keyBarLayout.shortcuts, defaults: KeyBarLayout.defaultShortcuts
                    ) { letter in
                        ("⌃" + letter.uppercased(), String(localized: "Control \(letter.uppercased())"))
                    }
                }
                NavigationLink("Function Keys") {
                    KeyBarGroupEditor(
                        title: "Function Keys", items: $settings.keyBarLayout.functionKeys, defaults: KeyBarLayout.defaultFunctionKeys
                    ) { number in
                        ("F\(number)", "F\(number)")
                    }
                }
                Toggle("Use Symbols", isOn: $settings.keyBarSymbols)
                Toggle("Haptic Feedback", isOn: $settings.keyBarHaptics)
            } header: {
                Text("Key Bar")
            } footer: {
                KeyBarPreview(layout: settings.keyBarLayout, symbols: settings.keyBarSymbols)
                    .padding(.top, 6)
            }

            Section {
                TimingRow("Repeat Delay", value: $settings.joystickDelay, in: 0.15...1.0)
                TimingRow("Up and Down Interval", value: $settings.joystickVerticalInterval, in: 0.03...0.3)
                TimingRow("Left and Right Interval", value: $settings.joystickHorizontalInterval, in: 0.02...0.3)
            } header: {
                Text("Arrow Joystick")
            } footer: {
                Text("Drag from the joystick to send an arrow; hold to repeat.")
            }

            Section {
                Button("Reset Keyboard Settings", role: .destructive, action: reset)
            }
        }
        .navigationTitle("Keyboard")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func reset() {
        settings.keyBarLayout = .standard
        settings.keyBarSymbols = false
        settings.hardwareKeyRepeats = true
        settings.hardwareRepeatsLetters = true
        settings.hardwareRepeatDelay = 0.4
        settings.hardwareRepeatInterval = 0.04
        settings.joystickDelay = 0.32
        settings.joystickVerticalInterval = 0.09
        settings.joystickHorizontalInterval = 0.055
    }
}

/// A duration in seconds: a slider with the value in milliseconds.
private struct TimingRow: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>

    init(_ title: LocalizedStringKey, value: Binding<Double>, in range: ClosedRange<Double>) {
        self.title = title
        _value = value
        self.range = range
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title) {
                Text(Duration.milliseconds(Int(value * 1000)), format: .units(allowed: [.milliseconds], width: .abbreviated))
                    .monospacedDigit()
            }
            Slider(value: $value, in: range, step: 0.005)
                .accessibilityLabel(title)
        }
    }
}

/// The shown keys as caps, in order.
private struct KeyBarPreview: View {
    let layout: KeyBarLayout
    let symbols: Bool

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                ForEach(layout.shownSlots, id: \.self) { slot in
                    Text(verbatim: title(slot))
                        .font(.caption.monospaced())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(.fill.secondary, in: .rect(cornerRadius: 5))
                }
                Image(systemName: "dpad")
            }
        }
        .scrollIndicators(.hidden)
        .accessibilityHidden(true)
    }

    private func title(_ slot: KeyBarLayout.Slot) -> String {
        switch slot {
        case .key(.characters): layout.characters.prefix(4).joined()
        case let .key(key): key.title(symbols: symbols)
        case let .custom(id): layout.customKey(id)?.title ?? ""
        }
    }
}
