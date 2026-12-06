import SwiftUI

/// Asks for a server port to forward and open in the app. Return or Open commits a port
/// from 1 to 65535; anything else keeps the page open.
struct ForwardPortPage: View {
    /// Ports the terminal's programs listen on, offered first.
    let suggested: [UInt16]
    let commit: (UInt16) -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        Form {
            Section {
                TextField("Port", text: $text)
                    .keyboardType(.numberPad)
                    .font(.body.monospacedDigit())
                    .focused($isFocused)
                    .onSubmit(open)
                Button("Open", systemImage: "globe", action: open)
                    .disabled(port == nil)
            } footer: {
                Text("Forwards the server's port to this device and shows it in the app. Ports 1 to 65535.")
            }
            if !suggested.isEmpty {
                Section("Listening") {
                    ForEach(suggested, id: \.self) { port in
                        Button(port.formatted(.number.grouping(.never))) { commit(port) }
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

    private func open() {
        if let port { commit(port) }
    }
}
