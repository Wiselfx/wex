import SwiftUI

/// Shown while no server is saved: what to run on the computer, and the three ways to add
/// it here.
struct FirstRunView: View {
    let scan: () -> Void
    let signIn: () -> Void
    let enterAddress: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "terminal")
                        .font(.largeTitle)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text("Connect to a wex-server")
                        .font(.title2.bold())
                    Text("Terminals run on the computer and keep running when this device sleeps or disconnects.")
                        .foregroundStyle(.secondary)
                }
                step(1, "On the computer, start the server:") {
                    Text(verbatim: "wex-server --tailnet wex")
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.fill.tertiary, in: .rect(cornerRadius: 8))
                    Text("Without `--tailnet`, it serves the local network only.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                step(2, "Here, join the same tailnet:") {
                    Button("Sign In to Tailnet", systemImage: "network", action: signIn)
                        .buttonStyle(.bordered)
                }
                step(3, "Add the server:") {
                    VStack(alignment: .leading, spacing: 10) {
                        if QRScannerView.isAvailable {
                            Button("Scan the Code from `wex-server pair`", systemImage: "qrcode.viewfinder", action: scan)
                                .buttonStyle(.borderedProminent)
                        }
                        Button("Enter Address", systemImage: "keyboard", action: enterAddress)
                            .buttonStyle(.bordered)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 520, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private func step(_ number: Int, _ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number, format: .number)
                .font(.headline.monospacedDigit())
                .frame(width: 28, height: 28)
                .background(.tint.opacity(0.15), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.headline)
                content()
            }
        }
        .accessibilityElement(children: .contain)
    }
}
