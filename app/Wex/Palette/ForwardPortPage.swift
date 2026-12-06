import SwiftUI

/// Asks for a port to forward and open in the app: on the server, or with a host, on a
/// machine the server reaches. Return or Open commits a port from 1 to 65535; anything else
/// keeps the page open.
struct ForwardPortPage: View {
    /// Ports the terminal's programs listen on, offered first.
    let suggested: [UInt16]
    let commit: (_ port: UInt16, _ host: String?) -> Void
    @State private var text = ""
    @State private var host = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        Form {
            Section {
                TextField("Port", text: $text)
                    .keyboardType(.numberPad)
                    .font(.body.monospacedDigit())
                    .focused($isFocused)
                    .onSubmit(open)
                TextField("Host", text: $host, prompt: Text("The server"))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(open)
                Button("Open", systemImage: "globe", action: open)
                    .disabled(port == nil || !isValidHost)
            } footer: {
                Text("Forwards the port to this device and shows it in the app. Ports 1 to 65535. With a host (a name or address the server reaches, such as a machine on its network), the connection goes from the server to that host.")
            }
            if !suggested.isEmpty {
                Section("Listening") {
                    ForEach(suggested, id: \.self) { port in
                        Button(port.formatted(.number.grouping(.never))) { commit(port, nil) }
                            .font(.body.monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
        .navigationTitle("Forward Port")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { isFocused = true }
    }

    private var port: UInt16? {
        UInt16(text.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? $0 : nil }
    }

    private var trimmedHost: String? {
        let trimmed = host.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var isValidHost: Bool {
        guard let trimmedHost else { return true }
        return trimmedHost.count <= 253 && !trimmedHost.contains(where: { $0.isWhitespace || $0 == "/" })
    }

    private func open() {
        if let port, isValidHost { commit(port, trimmedHost) }
    }
}
