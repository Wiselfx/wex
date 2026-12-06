import Ghostty
import SwiftUI

/// The one row of a card with no tabs to show: a spinner while they load, "No tabs" when
/// there are none, and the same with a retry after a load failed. Waiting longer than
/// ``loadingTimeout`` counts as failing (`onTimeout`).
struct SessionStateRow: View {
    enum Kind {
        case loading
        case empty
        case failed
    }

    let kind: Kind
    var retry: () -> Void = {}
    var onTimeout: () -> Void = {}

    /// How long a card waits for its tabs before it offers a retry.
    static let loadingTimeout: Duration = .seconds(15)

    var body: some View {
        HStack(spacing: 8) {
            switch kind {
            case .loading:
                ProgressView()
                Text("Loading tabs…")
            case .empty:
                Text("No tabs")
            case .failed:
                Text("No tabs")
                Spacer(minLength: 0)
                Button("Retry Loading Tabs", systemImage: "arrow.clockwise", action: retry)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .frame(width: HomeListMetrics.hitSize, height: HomeListMetrics.hitSize)
                    .contentShape(.rect)
                    .accessibilityIdentifier("session-tabs-retry")
            }
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, HomeListMetrics.sideMargin)
        .frame(maxWidth: .infinity, minHeight: HomeListMetrics.rowMinHeight, alignment: .leading)
        .task(id: kind) {
            guard kind == .loading else { return }
            try? await Task.sleep(for: Self.loadingTimeout)
            guard !Task.isCancelled else { return }
            onTimeout()
        }
    }
}
