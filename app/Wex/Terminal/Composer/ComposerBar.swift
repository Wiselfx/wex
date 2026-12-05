import SwiftUI

/// A text box over the bottom of the terminal for writing input with the system's text
/// tools: autocorrect, dictation, selection, paste. Send pastes the text into the terminal
/// (bracketed when the program asks for it) and presses Return. The draft stays with the
/// session while the box is closed.
struct ComposerBar: View {
    @Bindable var session: TerminalSession
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Button("Close Composer", systemImage: "xmark") { session.isComposing = false }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(width: 36, height: 36)
            TextField("Input", text: $session.draft, axis: .vertical)
                .lineLimit(1...8)
                .focused($focused)
                .textInputAutocapitalization(.sentences)
                .padding(.vertical, 8)
                .submitLabel(.return)
            Button("Send", systemImage: "arrow.up.circle.fill", action: send)
                .labelStyle(.iconOnly)
                .font(.title2)
                .buttonStyle(.borderless)
                .frame(width: 36, height: 36)
                .disabled(session.draft.isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(.horizontal, 6)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
        .onAppear { focused = true }
        .sensoryFeedback(.impact(weight: .light), trigger: session.sentDrafts)
    }

    private func send() {
        session.sendDraft()
        focused = true
    }
}
