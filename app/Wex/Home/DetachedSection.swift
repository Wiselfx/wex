import Ghostty
import SwiftUI

/// The terminals in no window: a quiet title, unless the server has no sessions, and `content`: a card.
struct DetachedSection<Content: View>: View {
    let showsTitle: Bool
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            if showsTitle {
                Text("Terminals")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, HomeListMetrics.sideMargin)
                    .frame(maxWidth: .infinity, minHeight: HomeListMetrics.hitSize, alignment: .leading)
                    .padding(.horizontal, HomeListMetrics.sideMargin)
                    .padding(.top, HomeListMetrics.headingTop(isFirst: false))
                    .padding(.bottom, HomeListMetrics.headingBottom)
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
    }
}
