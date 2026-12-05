import Ghostty
import SwiftUI

/// A theme color that may be unset: a switch, then the color while it is on.
struct OptionalThemeColorRow: View {
    let title: LocalizedStringResource
    @Binding var color: RGB?
    /// The color a switched-on row starts with.
    let initial: RGB

    init(_ title: LocalizedStringResource, color: Binding<RGB?>, initial: RGB) {
        self.title = title
        _color = color
        self.initial = initial
    }

    var body: some View {
        Toggle(isOn: Binding { color != nil } set: { color = $0 ? initial : nil }) {
            Text(title)
        }
        if let value = color {
            ThemeColorRow(title, color: Binding { value } set: { color = $0 })
        }
    }
}
