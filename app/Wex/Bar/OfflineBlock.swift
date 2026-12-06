import SwiftUI

/// What a list shows when the device has no network path and nothing is cached: a crossed
/// Wi-Fi glyph and two lines, one accessibility element. In a scroll view, so the lines stay
/// reachable at large text sizes.
struct OfflineBlock: View {
    /// The server is reached through the tailnet; the wording names it.
    let viaTailnet: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize = 44

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: symbolSize, weight: .thin))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 4)
                Text(headline)
                    .font(.subheadline.weight(.medium))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
        .defaultScrollAnchor(.center)
        .scrollBounceBehavior(.basedOnSize)
        .scrollEdgeEffectHidden(true, for: .top)
    }

    private var headline: LocalizedStringKey {
        viaTailnet ? "You may not be connected to the tailnet." : "No network connection."
    }

    private var detail: LocalizedStringKey {
        viaTailnet ? "Hosts on the tailnet need it to connect." : "Connect to Wi-Fi or cellular to reach the server."
    }
}
