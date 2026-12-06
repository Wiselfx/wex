import SwiftUI

/// A file being downloaded for Quick Look.
struct DownloadBanner: View {
    let name: String

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("Downloading \(name)")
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
}
