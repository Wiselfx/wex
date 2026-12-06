import Ghostty
import SwiftUI

/// One row of a card: `content` on the card's fill, inset from the screen's sides, rounded as
/// ``HomeListMetrics/cornerRadii(position:count:)`` says, and split from the next row by a
/// hairline that starts under the title. A card is `count` of these in a column; the rows
/// are separate views so each can move, fade and leave on its own.
///
/// The fill is a faint tint of the primary colour in dark appearance and the grouped
/// content colour in light, so the card reads lighter than the screen in both. Corner and fill
/// changes are never animated: a row that becomes first or last changes shape at once.
struct CardRow<Content: View>: View {
    let position: Int
    let count: Int
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let radii = HomeListMetrics.cornerRadii(position: position, count: count)
        content
            .background {
                radii.shape
                    .fill(colorScheme == .dark ? AnyShapeStyle(Color.primary.opacity(0.08)) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)))
                    .transaction { $0.animation = nil }
            }
            .overlay(alignment: .bottom) {
                if HomeListMetrics.showsSeparator(position: position, count: count) {
                    Rectangle()
                        .fill(.separator)
                        .frame(height: HomeListMetrics.separatorThickness)
                        .padding(.leading, HomeListMetrics.separatorLeadingInset)
                        .padding(.trailing, HomeListMetrics.separatorTrailingInset)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, HomeListMetrics.sideMargin)
    }
}
