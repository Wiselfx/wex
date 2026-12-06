import SwiftUI

/// Progress of files being uploaded for insertion into the terminal.
struct UploadBanner: View {
    let attachments: [Attachment]

    var body: some View {
        HStack(spacing: 8) {
            ProgressView(value: fraction)
                .progressViewStyle(.circular)
                .controlSize(.small)
            Group {
                if let only = attachments.first, attachments.count == 1 {
                    Text("Uploading \(only.name)")
                } else {
                    Text("Uploading \(attachments.count) files")
                }
            }
            .lineLimit(1)
            .truncationMode(.middle)
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .padding(.top, 8)
        .transition(.moving(.move(edge: .top).combined(with: .opacity)))
        .accessibilityElement(children: .combine)
    }

    /// Bytes sent over bytes total.
    private var fraction: Double {
        let total = attachments.reduce(0) { $0 + Double($1.size) }
        guard total > 0 else { return 0 }
        let sent = attachments.reduce(0.0) { sum, item in
            switch item.state {
            case let .uploading(f): sum + f * Double(item.size)
            case .uploaded, .failed: sum + Double(item.size)
            case .waiting: sum
            }
        }
        return sent / total
    }
}
