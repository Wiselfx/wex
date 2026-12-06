import SwiftUI

/// A short line, centred over a list that has nothing to show: secondary, no icon, no
/// button. Fades in and out when placed in an `if`.
struct ListMessage: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            .transition(.opacity)
    }
}
