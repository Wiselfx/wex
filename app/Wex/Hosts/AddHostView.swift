import SwiftUI

struct AddHostView: View {
    @Environment(HostStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""

    private var url: URL? {
        let trimmed = address.trimmingCharacters(in: .whitespaces)
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: withScheme), url.host() != nil,
              ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        return url
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Address", text: $address, prompt: Text("box.tail1234.ts.net"))
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Name", text: $name, prompt: Text(url?.host() ?? "My server"))
                } footer: {
                    Text("Reach your server over your tailnet with `tailscale serve`. Never expose it with Funnel.")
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
                        store.add(SavedHost(name: label, url: url))
                        dismiss()
                    }
                    .disabled(url == nil)
                }
            }
        }
    }
}
