import SwiftUI
import WexProtocol

/// A small dot in the color of the most urgent program state of a group of blocks (a
/// window, a session). Nothing when all are idle.
struct ActivityDot: View {
    let state: Activity.State?

    var body: some View {
        if let state {
            Circle()
                .fill(state.color)
                .frame(width: 7, height: 7)
                .accessibilityLabel(label(state))
        }
    }

    private func label(_ state: Activity.State) -> Text {
        switch state {
        case .blocked: Text("Waiting")
        case .error: Text("Failed")
        case .working: Text("Working")
        case .done: Text("Done")
        case .idle: Text("")
        }
    }
}
