import SwiftUI

/// A program's status sentence on one line, in a low-strength capsule under its row. Fades in
/// with the row; a new sentence cross-fades over the old. Hidden from VoiceOver: the row
/// speaks the message as its value.
struct ActivityMessageCapsule: View {
    let message: String
    @State private var isRevealed = false

    var body: some View {
        Text(message)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(.quaternary, in: .capsule)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentTransition(.opacity)
            .animation(Motion.fading(Motion.capsule), value: message)
            .opacity(isRevealed ? 1 : 0)
            .onAppear(perform: reveal)
            .accessibilityHidden(true)
    }

    private func reveal() {
        withAnimation(Motion.fading(Motion.reveal)) { isRevealed = true }
    }
}
