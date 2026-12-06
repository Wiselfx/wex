import SwiftUI

/// State of the in-app tailnet node, with login and start/stop. `embedded`: pushed inside
/// Settings; otherwise a sheet of its own with Done.
struct TailnetView: View {
    var embedded = false
    @Environment(Tailnet.self) private var tailnet
    @Environment(\.dismiss) private var dismiss
    @State private var hostname = ""
    @State private var controlURL = ""
    @State private var isConfirmingSignOut = false

    var body: some View {
        if embedded {
            content
        } else {
            NavigationStack {
                content
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }
                        }
                    }
            }
        }
    }

    private var content: some View {
            Form {
                Section {
                    LabeledContent("State", value: stateText)
                } footer: {
                    Text("In-app Tailscale node. Hosts marked tailnet connect through it. No VPN profile.")
                }
                actions
                if tailnet.state.isRunning || tailnet.state == .needsApproval {
                    Section {
                        Button("Sign Out", role: .destructive) { isConfirmingSignOut = true }
                    } footer: {
                        Text("Signing out removes this device's keys; the next start asks for a login.")
                    }
                }
                Section {
                    TextField("Device Name", text: $hostname)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Control Server", text: $controlURL, prompt: Text("Tailscale"))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if hostname != tailnet.hostname || controlURL != tailnet.controlURL {
                        Button("Save") { save() }
                            .disabled(!isValid)
                    }
                } header: {
                    Text("Node")
                } footer: {
                    Text(nodeFooter)
                }
            }
            .confirmationDialog("Sign out of the tailnet?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    Task {
                        await tailnet.stop()
                        tailnet.forgetLogin()
                    }
                }
            } message: {
                Text("Servers reached through the tailnet disconnect until the device logs in again.")
            }
            .onAppear {
                hostname = tailnet.hostname
                controlURL = tailnet.controlURL
            }
            .navigationTitle("Tailnet")
            .navigationBarTitleDisplayMode(.inline)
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

    private var isValid: Bool {
        Tailnet.isValidHostname(hostname) && Tailnet.isValidControlURL(controlURL)
    }

    private var nodeFooter: String {
        if !Tailnet.isValidHostname(hostname) {
            return String(localized: "A device name is 1 to 63 lowercase letters, digits and hyphens, not starting or ending with a hyphen.")
        }
        if !Tailnet.isValidControlURL(controlURL) {
            return String(localized: "A control server is an https address, such as a Headscale server. Empty: Tailscale.")
        }
        return String(localized: "Changes apply when the node next starts; saving restarts a running node. A new control server needs a new login.")
    }

    /// Stores the node settings. A new control server starts from a fresh login (the old
    /// keys belong to the old server); a running node restarts with them.
    private func save() {
        let restart = tailnet.state != .off
        let newControl = controlURL.trimmingCharacters(in: .whitespaces)
        let changesControl = newControl != tailnet.controlURL
        tailnet.hostname = hostname
        tailnet.controlURL = newControl
        Task {
            if restart { await tailnet.stop() }
            if changesControl { tailnet.forgetLogin() }
            if restart { tailnet.start() }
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
