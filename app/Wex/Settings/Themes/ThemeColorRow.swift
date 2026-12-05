import Ghostty
import SwiftUI

/// One theme color: a name, its hex value and a color picker.
struct ThemeColorRow: View {
    let title: Text
    var index: Int?
    @Binding var color: RGB

    init(_ title: LocalizedStringResource, index: Int? = nil, color: Binding<RGB>) {
        self.title = Text(title)
        self.index = index
        _color = color
    }

    var body: some View {
        ColorPicker(selection: Binding { Color(color) } set: { color = RGB($0) }, supportsOpacity: false) {
            HStack {
                if let index {
                    Text(index, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 20, alignment: .leading)
                }
                title
                Spacer()
                Text(verbatim: color.hex)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
    }
}
