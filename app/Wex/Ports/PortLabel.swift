import SwiftUI

/// A listening port, as a compact capsule: `:5173`.
struct PortLabel: View {
    let port: UInt16
    var isForwarded = false

    var body: some View {
        Label {
            Text(verbatim: ":\(port)")
                .monospacedDigit()
        } icon: {
            Image(systemName: isForwarded ? "antenna.radiowaves.left.and.right" : "network")
        }
        .labelStyle(.titleAndIcon)
        .font(.caption2.weight(.medium))
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.fill.tertiary, in: .capsule)
        .accessibilityLabel(isForwarded ? "Port \(port), forwarded" : "Port \(port)")
    }
}
