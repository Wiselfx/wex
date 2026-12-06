import SwiftUI

/// A Settings hub row: a symbol on a coloured tile, the title, and the current value.
struct SettingsRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    let color: Color
    let value: String?

    var body: some View {
        LabeledContent {
            if let value { Text(value) }
        } label: {
            Label {
                Text(title)
            } icon: {
                Image(systemName: systemImage)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(color.gradient, in: .rect(cornerRadius: 7))
            }
        }
    }
}
