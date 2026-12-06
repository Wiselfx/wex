import SwiftUI

/// The heading of one group in the activity view: its title and a chevron that turns a
/// quarter turn when the group is open. Tapping it folds or unfolds the group; the caller
/// animates the change.
struct ActivityGroupHeader: View {
    let title: LocalizedStringKey
    let isOpen: Bool
    let toggle: () -> Void

    /// The chevron's rotation in degrees: pointing down when open, right when shut.
    static func angle(isOpen: Bool) -> Double {
        isOpen ? 90 : 0
    }

    var body: some View {
        Button(action: toggle) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(Self.angle(isOpen: isOpen)))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.secondary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .textCase(nil)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
    }
}
