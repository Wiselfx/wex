import SwiftUI

/// Keys the software keyboard lacks.
struct KeyBar: View {
    @Bindable var session: TerminalSession

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                key("esc", label: "Escape") { session.send(InputEncoder.key(.escape)) }
                key("tab", label: "Tab") { session.send(InputEncoder.key(.tab)) }
                Toggle(isOn: $session.isControlLatched) {
                    Text("ctrl")
                        .font(.body.monospaced())
                        .frame(minWidth: 32)
                }
                .toggleStyle(.button)
                .accessibilityLabel("Control")
                .accessibilityHint("Applies Control to the next key you type.")
                key("arrow.left", symbol: true, label: "Left") { session.send(InputEncoder.key(.left)) }
                key("arrow.down", symbol: true, label: "Down") { session.send(InputEncoder.key(.down)) }
                key("arrow.up", symbol: true, label: "Up") { session.send(InputEncoder.key(.up)) }
                key("arrow.right", symbol: true, label: "Right") { session.send(InputEncoder.key(.right)) }
                key("|", label: "Pipe") { session.type("|") }
                key("~", label: "Tilde") { session.type("~") }
                key("/", label: "Slash") { session.type("/") }
                key("-", label: "Dash") { session.type("-") }
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .buttonStyle(.bordered)
        .background(.bar)
    }

    private func key(_ title: String, symbol: Bool = false, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if symbol {
                    Label(label, systemImage: title)
                        .labelStyle(.iconOnly)
                } else {
                    Text(verbatim: title)
                        .font(.body.monospaced())
                }
            }
            .frame(minWidth: 32)
        }
        .accessibilityLabel(label)
    }
}
