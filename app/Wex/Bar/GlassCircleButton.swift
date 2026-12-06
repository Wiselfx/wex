import SwiftUI

/// A round glass button with an icon and a label for VoiceOver. Tinted with the accent while
/// `isTinted`, as a switch that is on.
struct GlassCircleButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    var isTinted = false
    var shortcut: KeyboardShortcut?
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var size = GlassBar.piece

    init(
        _ title: LocalizedStringKey, systemImage: String, isTinted: Bool = false,
        shortcut: KeyboardShortcut? = nil, action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.isTinted = isTinted
        self.shortcut = shortcut
        self.action = action
    }

    var body: some View {
        if let shortcut {
            button.keyboardShortcut(shortcut)
        } else {
            button
        }
    }

    private var button: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(width: size, height: size)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(isTinted ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .circle)
        .animation(Motion.fading(Motion.fade), value: isTinted)
    }
}
