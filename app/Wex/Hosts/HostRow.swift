import SwiftUI

/// A saved server in the host list: its name and address, and a dot while it is connected.
struct HostRow: View {
    let host: SavedHost
    let isOnline: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(host.name)
                Text(host.url.absoluteString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isOnline {
                Circle()
                    .fill(.green)
                    .frame(width: 8, height: 8)
                    .accessibilityLabel("Online")
            }
        }
    }
}
