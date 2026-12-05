import Ghostty
import SwiftUI

/// Keys the software keyboard lacks, shown as the keyboard's accessory: Escape, Tab,
/// sticky modifiers, common symbols, an arrow joystick, and a key to hide the keyboard.
struct KeyBar: View {
    let session: TerminalSession
    let settings: TerminalSettings
    let hideKeyboard: () -> Void
    @State private var presses = 0

    var body: some View {
        HStack(spacing: 0) {
            keys
            ArrowJoystick(haptics: settings.keyBarHaptics) { press(Ghostty.KeyPress(key: $0)) }
                .padding(.horizontal, 6)
            Divider()
                .padding(.vertical, 10)
            Button("Hide Keyboard", systemImage: "keyboard.chevron.compact.down", action: hideKeyboard)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(minWidth: 44, minHeight: 44)
                .padding(.horizontal, 4)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: presses) { _, _ in settings.keyBarHaptics }
    }

    private var keys: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                key("esc", label: "Escape") { press(Ghostty.KeyPress(key: .escape)) }
                key("tab", label: "Tab") { press(Ghostty.KeyPress(key: .tab, text: "\t")) }
                ModifierKey(title: "ctrl", label: "Control", modifier: .control, session: session)
                ModifierKey(title: "alt", label: "Option", modifier: .alt, session: session)
                ModifierKey(title: "shift", label: "Shift", modifier: .shift, session: session)
                ForEach(Self.symbols, id: \.self) { symbol in
                    key(symbol, label: LocalizedStringKey(symbol)) { type(symbol) }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .buttonStyle(KeyCapStyle())
        .sensoryFeedback(.selection, trigger: session.modifiers) { _, _ in settings.keyBarHaptics }
    }

    private static let symbols = ["|", "~", "/", "-", "_", "`", "\\", "*", "&", "$", "<", ">", "[", "]", "{", "}"]

    private func press(_ key: Ghostty.KeyPress) {
        presses += 1
        session.press(key)
    }

    private func type(_ text: String) {
        presses += 1
        session.type(text)
    }

    private func key(_ title: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.body.monospaced())
                .frame(minWidth: 22)
        }
        .accessibilityLabel(label)
    }
}

/// A modifier key: off, once (filled) or locked (filled, with a bar under the title).
private struct ModifierKey: View {
    let title: String
    let label: LocalizedStringKey
    let modifier: KeyModifiers
    let session: TerminalSession

    var body: some View {
        let state = session.modifiers.state(of: modifier)
        Button { session.tap(modifier) } label: {
            Text(verbatim: title)
                .font(.body.monospaced())
                .underline(state == .locked)
                .frame(minWidth: 34)
        }
        .buttonStyle(KeyCapStyle(isOn: state != .off))
        .accessibilityLabel(label)
        .accessibilityValue(state == .locked ? "Locked" : state == .once ? "On for the next key" : "Off")
        .accessibilityHint("Tap to apply to the next key. Tap twice to lock.")
    }
}

/// A key cap: a rounded fill, the accent colour while on, dimmed while pressed.
struct KeyCapStyle: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 8)
            .frame(minHeight: 34)
            .foregroundStyle(isOn ? Color.white : Color.primary)
            .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.secondary), in: .rect(cornerRadius: 8))
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}
