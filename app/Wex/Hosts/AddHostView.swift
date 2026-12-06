import SwiftUI
import WexClient

/// Adds a server by address, by scanning the QR code `wex-server pair` prints, or from a
/// `wex://add` link (shown here for confirmation before anything is saved). Also edits a
/// saved server.
struct AddHostView: View {
    @Environment(HostStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var viaTailnet = true
    @State private var name = ""
    @State private var address = ""
    @State private var isScanning = false
    @State private var startupCommand = ""
    /// The saved server being edited.
    private var editing: SavedHost?

    init(editing host: SavedHost) {
        editing = host
        _address = State(initialValue: host.url.absoluteString)
        _name = State(initialValue: host.name)
        _viaTailnet = State(initialValue: host.viaTailnet)
        _startupCommand = State(initialValue: host.startupCommand)
    }

    init(startsScanning: Bool) {
        _isScanning = State(initialValue: startsScanning)
    }

    init(link: HostLink? = nil) {
        if let link {
            _address = State(initialValue: link.url.absoluteString)
            _name = State(initialValue: link.name)
            _viaTailnet = State(initialValue: link.isTailnet)
        }
    }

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

    /// A saved server with the same address.
    private var existing: SavedHost? {
        guard let url else { return nil }
        return store.hosts.first {
            $0.id != editing?.id && $0.url.host()?.lowercased() == url.host()?.lowercased() && $0.url.port == url.port
        }
    }

    /// Why the startup command can't be split into words, if it can't.
    private var commandProblem: String? {
        do {
            _ = try ShellWords.split(startupCommand)
            return nil
        } catch {
            return String(localized: "Check the command's quotes and backslashes.")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if QRScannerView.isAvailable, editing == nil {
                    Section {
                        Button("Scan QR Code", systemImage: "qrcode.viewfinder") { isScanning = true }
                    } footer: {
                        Text("`wex-server pair` on the server prints the code. The code holds the address, no credential; the device must be admitted on the tailnet.")
                    }
                }
                Section {
                    TextField("Address", text: $address, prompt: Text("wex.tail1234.ts.net"))
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Name", text: $name, prompt: Text(url?.host() ?? "Name"))
                    Toggle("Via Tailnet", isOn: $viaTailnet)
                } footer: {
                    if let existing {
                        Text("Already added as \(existing.name).")
                            .foregroundStyle(.orange)
                    } else {
                        Text("Address of a wex-server. `--tailnet NAME` serves on NAME.TAILNET.ts.net; scheme optional: https via tailnet, otherwise http. Via Tailnet: connect through the in-app tailnet node.")
                    }
                }
                Section {
                    TextField("Startup Command", text: $startupCommand, prompt: Text("Login shell"))
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    if let commandProblem {
                        Text(commandProblem)
                            .foregroundStyle(.red)
                    } else {
                        Text("Program and arguments for new terminals on this server, with shell quoting; for example `tmux new -A -s main`. Empty: the login shell.")
                    }
                }
            }
            .navigationTitle(editing == nil ? "Add Server" : "Edit Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editing == nil ? "Add" : "Save", action: add)
                        .disabled(url == nil || existing != nil || commandProblem != nil)
                }
            }
            .sheet(isPresented: $isScanning) {
                NavigationStack {
                    QRScannerView { link in
                        address = link.url.absoluteString
                        name = link.name
                        viaTailnet = link.isTailnet
                        isScanning = false
                    }
                    .ignoresSafeArea()
                    .navigationTitle("Scan QR Code")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel", role: .cancel) { isScanning = false }
                        }
                    }
                }
            }
        }
    }

    private func add() {
        guard let url else { return }
        let label = name.isEmpty ? (url.host() ?? url.absoluteString) : name
        let command = startupCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        if var host = editing {
            host.name = label
            host.url = url
            host.viaTailnet = viaTailnet
            host.startupCommand = command
            store.update(host)
        } else {
            store.add(SavedHost(name: label, url: url, viaTailnet: viaTailnet, startupCommand: command))
        }
        dismiss()
    }
}
