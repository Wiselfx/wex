import Ghostty
import SwiftUI
import WexProtocol

/// The line above a session's card: its name, New Tab, and a chevron that folds the card.
/// Every control is 44 points square or more. The name folds too; its menu renames or closes
/// the session. While folded, a dot shows the most urgent status of its tabs.
struct SessionHeading: View {
    let item: SessionView
    /// The first session under its host sits closer to it.
    let isFirst: Bool
    let isFolded: Bool
    let isConnected: Bool
    /// The most urgent status among the session's tabs that the lists show.
    let state: Activity.State?
    let toggle: () -> Void
    let newTab: () -> Void
    let rename: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Menu {
                Button("Rename Session…", systemImage: "pencil", action: rename)
                Button("Close Session…", systemImage: "xmark", role: .destructive, action: close)
            } label: {
                HStack(spacing: 6) {
                    Text(item.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if isFolded {
                        ActivityDot(state: state)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, HomeListMetrics.sideMargin)
                .frame(maxWidth: .infinity, minHeight: HomeListMetrics.hitSize, alignment: .leading)
                .contentShape(.rect)
            } primaryAction: {
                toggle()
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(isFolded ? Text("Collapsed") : Text("Expanded"))
            .accessibilityHint(isFolded ? Text("Shows this session's tabs") : Text("Hides this session's tabs"))
            .accessibilityIdentifier("session-heading-\(item.id.rawValue)")
            Button(action: newTab) {
                Label("New Tab", systemImage: "plus.circle")
                    .labelStyle(.iconOnly)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: HomeListMetrics.hitSize, height: HomeListMetrics.hitSize)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!isConnected)
            .accessibilityIdentifier("session-new-tab-\(item.id.rawValue)")
            Button(action: toggle) {
                Label(isFolded ? "Expand Session" : "Collapse Session", systemImage: "chevron.right")
                    .labelStyle(.iconOnly)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(HomeListMetrics.chevronAngle(isFolded: isFolded)))
                    .animation(Motion.moving(Motion.disclosure), value: isFolded)
                    .frame(width: HomeListMetrics.hitSize, height: HomeListMetrics.hitSize)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("session-tabs-\(item.id.rawValue)")
        }
        .padding(.horizontal, HomeListMetrics.sideMargin)
        .padding(.top, HomeListMetrics.headingTop(isFirst: isFirst))
        .padding(.bottom, HomeListMetrics.headingBottom)
    }
}
