import SwiftUI

/// A file being downloaded for Quick Look: its name, how much has arrived, and Cancel.
struct DownloadBanner: View {
    let name: String
    let progress: Double?
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let progress {
                ProgressView(value: progress)
                    .progressViewStyle(.circular)
                    .controlSize(.small)
            } else {
                ProgressView()
                    .controlSize(.small)
            }
            Text("Downloading \(name)")
                .lineLimit(1)
                .truncationMode(.middle)
            Button("Cancel", systemImage: "xmark.circle.fill", action: cancel)
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Cancel Download")
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .padding(.top, 8)
        .transition(.moving(.move(edge: .top).combined(with: .opacity)))
        .accessibilityElement(children: .contain)
    }
}
