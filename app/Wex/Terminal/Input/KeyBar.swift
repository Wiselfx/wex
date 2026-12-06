import Ghostty
import SwiftUI

/// Keys the software keyboard lacks, shown as the keyboard's accessory in three glass
/// groups: the command palette and the composer; the keys of the layout in Settings >
/// Keyboard (Escape, Tab, sticky modifiers, characters, ...), scrolling; the arrow joystick
/// and a key to hide the keyboard.
struct KeyBar: View {
    let session: TerminalSession
    let settings: TerminalSettings
    let hideKeyboard: () -> Void
    @State private var presses = 0

    static let height: CGFloat = 52

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                HStack(spacing: 0) {
                    iconButton("Command Palette", systemImage: "command") { session.onShowPalette?() }
                    iconButton("Compose", systemImage: "square.and.pencil") {
                        hideKeyboard()
                        session.isComposing = true
                    }
                }
                .glassEffect(.regular.interactive(), in: .capsule)
                keys
                    .glassEffect(.regular, in: .capsule)
                HStack(spacing: 0) {
                    ArrowJoystick(haptics: settings.keyBarHaptics, timing: settings.joystick) { press(Ghostty.KeyPress(key: $0)) }
                        .padding(.leading, 4)
                    iconButton("Hide Keyboard", systemImage: "keyboard.chevron.compact.down", action: hideKeyboard)
                }
                .glassEffect(.regular.interactive(), in: .capsule)
            }
            .padding(.horizontal, 8)
            .frame(height: 40)
        }
        .frame(height: Self.height)
        .sensoryFeedback(.impact(weight: .light), trigger: presses) { _, _ in settings.keyBarHaptics }
    }

    private func iconButton(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .font(.body)
            .foregroundStyle(.primary)
            .frame(width: 40, height: 40)
            .contentShape(.rect)
            .buttonStyle(.plain)
    }

    private var keys: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(settings.keyBarLayout.shownSlots, id: \.self) { slot in
                    switch slot {
                    case let .key(item):
                        builtIn(item)
                    case let .custom(id):
                        if let custom = settings.keyBarLayout.customKey(id) {
                            key(custom.title, label: custom.spokenName) { send(custom) }
                        }
                    }
                }
            }
            .padding(.horizontal, 6)
        }
        .scrollIndicators(.hidden)
        .mask {
            // Keys fade at the group's ends instead of being cut.
            LinearGradient(stops: [
                .init(color: .clear, location: 0), .init(color: .black, location: 0.04),
                .init(color: .black, location: 0.96), .init(color: .clear, location: 1),
            ], startPoint: .leading, endPoint: .trailing)
        }
        .buttonStyle(KeyCapStyle())
        .sensoryFeedback(.selection, trigger: session.modifiers) { _, _ in settings.keyBarHaptics }
    }

    @ViewBuilder private func builtIn(_ item: KeyBarLayout.Key) -> some View {
        let title = item.title(symbols: settings.keyBarSymbols)
        if let modifier = item.modifier {
            ModifierKey(title: title, label: item.name, modifier: modifier, session: session)
        } else if let keyPress = item.press {
            key(title, label: item.name) { press(keyPress) }
        } else if item == .paste {
            // The system paste control reads the clipboard without asking each time.
            PasteButton(payloadType: String.self) { strings in
                let text = strings.joined(separator: "\n")
                Task { @MainActor in
                    presses += 1
                    session.pasteClipboard(text)
                }
            }
            .labelStyle(.iconOnly)
            .buttonBorderShape(.roundedRectangle(radius: 8))
            .controlSize(.small)
        } else if item.isGroup {
            let isCollapsed = settings.keyBarLayout.collapsed.contains(item)
            groupCap(title, item: item, isCollapsed: isCollapsed)
            if !isCollapsed { groupKeys(item) }
        }
    }

    /// Collapses or expands its group's keys, which follow it.
    private func groupCap(_ title: String, item: KeyBarLayout.Key, isCollapsed: Bool) -> some View {
        Button {
            withAnimation(Motion.moving(.snappy(duration: 0.2))) {
                settings.keyBarLayout.collapsed.formSymmetricDifference([item])
            }
        } label: {
            HStack(spacing: 2) {
                Text(verbatim: title)
                    .font(.footnote.monospaced())
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.left")
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(.secondary)
        }
        .accessibilityLabel(item.name)
        .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
        .accessibilityHint(isCollapsed ? "Shows the group's keys." : "Hides the group's keys.")
    }

    @ViewBuilder private func groupKeys(_ item: KeyBarLayout.Key) -> some View {
        switch item {
        case .shortcuts:
            ForEach(settings.keyBarLayout.shownShortcuts, id: \.self) { letter in
                key("⌃" + letter.uppercased(), label: String(localized: "Control \(letter.uppercased())")) {
                    press(Ghostty.KeyPress(key: .letter(Character(letter)), modifiers: .control))
                }
            }
        case .functionKeys:
            ForEach(settings.keyBarLayout.shownFunctionKeys, id: \.self) { number in
                key("F\(number)", label: "F\(number)") { press(Ghostty.KeyPress(key: .function(number))) }
            }
        default:
            ForEach(settings.keyBarLayout.characters, id: \.self) { text in
                key(text, label: text) { type(text) }
            }
        }
    }

    private func send(_ custom: CustomKey) {
        presses += 1
        session.forgetTyped?()
        session.send(custom)
    }

    private func press(_ key: Ghostty.KeyPress) {
        presses += 1
        session.forgetTyped?()
        session.press(key)
    }

    private func type(_ text: String) {
        presses += 1
        session.forgetTyped?()
        session.type(text)
    }

    private func key(_ title: String, label: String, action: @escaping () -> Void) -> some View {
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
    let label: String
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

/// A key on the glass: the bare glyph, a tinted capsule while on, a light fill while pressed.
struct KeyCapStyle: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 6)
            .frame(minHeight: 32)
            .foregroundStyle(isOn ? Color.white : Color.primary)
            .background {
                if isOn {
                    Capsule().fill(.tint)
                } else if configuration.isPressed {
                    Capsule().fill(.fill.secondary)
                }
            }
            .contentShape(.capsule)
    }
}
