import SwiftUI

/// State of the in-app tailnet node, with login and start/stop.
struct TailnetView: View {
    @Environment(Tailnet.self) private var tailnet
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Device", value: Tailnet.hostname)
                    LabeledContent("State", value: stateText)
                } footer: {
                    Text("In-app Tailscale node. Hosts marked tailnet connect through it. No VPN profile.")
                }
                actions
            }
            .navigationTitle("Tailnet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private var actions: some View {
        switch tailnet.state {
        case .off, .failed:
            Section {
                Button("Start") { tailnet.start() }
            }
        case let .needsLogin(url):
            Section {
                Link("Log In", destination: url)
            } footer: {
                Text("Approve the device in the browser. State updates on return.")
            }
        case .needsApproval:
            Section {
                Button("Stop", role: .destructive) {
                    Task { await tailnet.stop() }
                }
            } footer: {
                Text("The tailnet's admin console lists this device for approval.")
            }
        case .starting, .running:
            Section {
                Button("Stop", role: .destructive) {
                    Task { await tailnet.stop() }
                }
            }
        }
    }

    private var stateText: String {
        switch tailnet.state {
        case .off: String(localized: "Off")
        case .starting:
            if let since = tailnet.startingSince, Date.now.timeIntervalSince(since) > 10 {
                String(localized: "Still starting after \(Int(Date.now.timeIntervalSince(since))) s")
            } else {
                String(localized: "Starting")
            }
        case .needsApproval: String(localized: "Waiting for admin approval")
        case .needsLogin: String(localized: "Login required")
        case let .running(name): name
        case let .failed(message): String(localized: "Failed: \(message)")
        }
    }
}
