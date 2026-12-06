import Ghostty
import SwiftUI

/// The line that opens a host's part of the list: a monitor (a spinner while it connects), the
/// name, under it the connection's state unless connected, and the host menu. The name and icon
/// fold the host's sessions.
struct HostHeader: View {
    let host: SavedHost
    /// Nil until the hub has started the host's session.
    let session: ServerSession?
    let isFolded: Bool
    let toggle: () -> Void

    @ScaledMetric(relativeTo: .body) private var iconSide = HomeListMetrics.tileSize

    var body: some View {
        let state = session?.state ?? .connecting
        HStack(spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: HomeListMetrics.rowSpacing) {
                    ZStack {
                        if state.isConnecting {
                            ProgressView()
                        } else {
                            Image(systemName: "desktopcomputer")
                                .font(.body)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: iconSide, height: iconSide)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(host.name)
                            .font(.body.weight(.semibold))
                            .lineLimit(1)
                        if let line = state.statusLine {
                            line
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: HomeListMetrics.hitSize)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isFolded ? Text("Collapsed") : Text("Expanded"))
            .accessibilityHint("Shows or hides this host's sessions")
            .accessibilityIdentifier("host-disclosure-\(host.id.uuidString)")
            HostMenu(host: host, session: session)
        }
        // The icon stands over the tiles of the rows below.
        .padding(.leading, HomeListMetrics.sideMargin * 2)
        .padding(.trailing, 20)
    }
}
