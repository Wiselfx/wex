import SwiftUI

/// Shows its content only after it has stayed in the hierarchy for `delay`.
struct DelayedAppearance<Content: View>: View {
    let delay: Duration
    @ViewBuilder let content: Content
    @State private var isVisible = false

    var body: some View {
        ZStack {
            if isVisible {
                content
                    .transition(.opacity)
            }
        }
        .task {
            guard (try? await Task.sleep(for: delay)) != nil else { return }
            withAnimation(Motion.fading(Motion.fade)) { isVisible = true }
        }
    }
}
