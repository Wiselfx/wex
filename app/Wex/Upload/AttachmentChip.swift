import SwiftUI

/// One composer attachment: thumbnail or file symbol, name, upload progress, remove button.
struct AttachmentChip: View {
    let attachment: Attachment
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            preview
                .frame(width: 28, height: 28)
                .clipShape(.rect(cornerRadius: 6))
                .overlay { progress }
            Text(attachment.name)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 120, alignment: .leading)
            Button("Remove \(attachment.name)", systemImage: "xmark.circle.fill", action: remove)
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
                .buttonStyle(.borderless)
        }
        .padding(.leading, 4)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(.fill.tertiary, in: .capsule)
        .accessibilityElement(children: .combine)
        .accessibilityValue(status)
    }

    @ViewBuilder private var preview: some View {
        if let thumbnail = attachment.thumbnail {
            Image(uiImage: thumbnail)
                .resizable()
                .scaledToFill()
        } else {
            Image(systemName: "doc")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var progress: some View {
        switch attachment.state {
        case .waiting, .uploading(0):
            ProgressView()
                .controlSize(.mini)
        case let .uploading(fraction):
            ProgressView(value: fraction)
                .progressViewStyle(.circular)
                .controlSize(.mini)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        case .uploaded:
            EmptyView()
        }
    }

    private var status: String {
        switch attachment.state {
        case .waiting: String(localized: "Waiting")
        case let .uploading(fraction): String(localized: "Uploading, \(Int(fraction * 100)) percent")
        case .uploaded: String(localized: "Uploaded")
        case let .failed(message): message
        }
    }
}
