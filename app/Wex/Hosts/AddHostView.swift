import SwiftUI

struct AddHostView: View {
    @Environment(HostStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var viaTailnet = true
    @State private var name = ""
    @State private var address = ""

    private var url: URL? {
        let trimmed = address.trimmingCharacters(in: .whitespaces)
        // `wex-server --tailnet` serves plain HTTP; WireGuard encrypts the tailnet path.
        let withScheme = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        guard let url = URL(string: withScheme), url.host() != nil,
              ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        return url
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Address", text: $address, prompt: Text("wex.tail1234.ts.net"))
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Name", text: $name, prompt: Text(url?.host() ?? "Name"))
                    Toggle("Via Tailnet", isOn: $viaTailnet)
                } footer: {
                    Text("Address of a wex-server. `--tailnet NAME` serves on NAME.TAILNET.ts.net; scheme and port optional, default http, port 80. Via Tailnet: connect through the in-app tailnet node.")
                }
            }
            .navigationTitle("Add Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let url else { return }
                        let label = name.isEmpty ? (url.host() ?? url.absoluteString) : name
                        store.add(SavedHost(name: label, url: url, viaTailnet: viaTailnet))
                        dismiss()
                    }
                    .disabled(url == nil)
                }
            }
        }
    }
}
