import SwiftUI
import WexProtocol

struct BlockRow: View {
    let block: BlockInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .lineLimit(1)
            HStack {
                Text(block.pwd.isEmpty ? block.command.joined(separator: " ") : block.pwd)
                    .lineLimit(1)
                    .truncationMode(.head)
                Spacer()
                if let code = block.exitCode {
                    Text("Exited \(code)")
                } else {
                    Text("\(block.cols)×\(block.rows)")
                        .monospacedDigit()
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var title: String {
        if !block.title.isEmpty { return block.title }
        return block.command.first.map { URL(filePath: $0).lastPathComponent } ?? String(localized: "Shell")
    }
}
