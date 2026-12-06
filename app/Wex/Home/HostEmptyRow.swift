import Ghostty
import SwiftUI

/// The only row of a connected host with no terminal at all.
struct HostEmptyRow: View {
    let create: () -> Void

    var body: some View {
        CardRow(position: 0, count: 1) {
            HStack(spacing: 8) {
                Text("No terminals")
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button("New Terminal", action: create)
                    .buttonStyle(.borderless)
            }
            .padding(.horizontal, HomeListMetrics.sideMargin)
            .frame(maxWidth: .infinity, minHeight: HomeListMetrics.rowMinHeight, alignment: .leading)
        }
    }
}
