import SwiftUI
import WexProtocol

/// The terminal screen's title: the program's mark on a tile, the terminal's name, and under
/// it where it lives (session, window) with a chevron for the title menu.
struct TerminalTitleLabel: View {
    let block: BlockInfo
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 8) {
            ProgramIcon(block: block, size: 16)
                .frame(width: 28, height: 28)
                .background(.quaternary, in: .rect(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: 3) {
                    Text(subtitle)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows windows and panes.")
    }
}
