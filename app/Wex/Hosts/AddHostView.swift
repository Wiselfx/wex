import SwiftUI

struct AddHostView: View {
    @Environment(HostStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var viaTailnet = true
    @State private var name = ""
    @State private var address = ""

    private var url: URL? {
        let trimmed = address.trimmingCharacters(in: .whitespaces)
        // App Transport Security admits plain HTTP only for local names and addresses, so a
        // `ts.net` name needs HTTPS; `wex-server --tailnet` serves it on 443.
        let scheme = viaTailnet ? "https" : "http"
        let withScheme = trimmed.contains("://") ? trimmed : "\(scheme)://\(trimmed)"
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
                    Text("Address of a wex-server. `--tailnet NAME` serves on NAME.TAILNET.ts.net; scheme optional: https via tailnet, otherwise http. Via Tailnet: connect through the in-app tailnet node.")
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
