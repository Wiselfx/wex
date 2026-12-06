import Ghostty
import SwiftUI

/// The note that a server restarted: when, and what that did to its terminals.
struct RestartNotice: View {
    let restartedAt: Date
    let dismiss: () -> Void

    var body: some View {
        CardRow(position: 0, count: 1) {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text("The server restarted at \(restartedAt, format: .dateTime.hour().minute()). Terminals are back with their history; programs that were running ended.")
                } icon: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .font(.footnote)
                Button("Dismiss", action: dismiss)
                    .buttonStyle(.borderless)
                    .font(.footnote)
            }
            .padding(HomeListMetrics.sideMargin)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, HomeListMetrics.headingTop(isFirst: true))
    }
}
