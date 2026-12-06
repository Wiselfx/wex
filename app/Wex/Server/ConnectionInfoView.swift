import SwiftUI

/// A server connection's state and measurements: round trips (pinged every second while
/// shown), how long the link has held, losses and the last failure, the network path, the
/// server's software, and forwarded ports. While the link is down, Reconnect Now skips
/// the wait.
struct ConnectionInfoView: View {
    let session: ServerSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Connection") {
                    LabeledContent("Address", value: session.host.url.absoluteString)
                    LabeledContent("Route", value: session.host.viaTailnet ? String(localized: "Tailnet (in-app node)") : String(localized: "Direct"))
                    LabeledContent("State", value: stateText)
                    if let since = diagnostics.connectedSince {
                        LabeledContent("Connected") {
                            Text(since, style: .relative)
                        }
                    }
                    LabeledContent("Network", value: diagnostics.path)
                    if session.downSince != nil {
                        Button("Reconnect Now", systemImage: "arrow.clockwise") {
                            session.reconnectNow()
                            session.terminals.resume()
                        }
                        .disabled(!session.isOnline)
                    }
                }
                Section {
                    LabeledContent("Latest", value: format(diagnostics.latest))
                    LabeledContent("Median", value: format(diagnostics.median))
                    LabeledContent("Worst", value: format(diagnostics.worst))
                } header: {
                    Text("Round Trip")
                } footer: {
                    Text("WebSocket pings over the control link, the last \(ConnectionDiagnostics.sampleLimit) samples.")
                }
                Section("Interruptions") {
                    LabeledContent("Links Lost", value: diagnostics.losses.formatted())
                    if let failure = diagnostics.lastFailure {
                        LabeledContent {
                            Text(failure.at, style: .relative)
                        } label: {
                            Text("Last Failure")
                            Text(failure.reason)
                        }
                    }
                }
                Section("Server") {
                    if case let .connected(hostname) = session.state {
                        LabeledContent("Host Name", value: hostname)
                    }
                    if let version = diagnostics.serverVersion {
                        LabeledContent("Version", value: version)
                    }
                    if let revision = diagnostics.apiRevision {
                        LabeledContent("API Revision", value: revision.formatted())
                    }
                    ForEach(session.forwards.keys.sorted(), id: \.self) { target in
                        LabeledContent("Forward \(target.name)") {
                            Text("Local \((session.forwards[target] ?? 0).formatted(.number.grouping(.never)))")
                        }
                    }
                }
            }
            .navigationTitle("Connection Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                while !Task.isCancelled {
                    await session.measureRoundTrip()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
    }

    private var diagnostics: ConnectionDiagnostics { session.diagnostics }

    private var stateText: String {
        switch session.state {
        case .connecting: String(localized: "Connecting")
        case .connected: String(localized: "Connected")
        case let .reconnecting(attempt, _): String(localized: "Reconnecting, attempt \(attempt)")
        case .halted: String(localized: "Stopped")
        }
    }

    private func format(_ duration: Duration?) -> String {
        guard let duration else { return "–" }
        let milliseconds = Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
        return milliseconds.formatted(.number.precision(.fractionLength(milliseconds < 10 ? 1 : 0))) + " ms"
    }
}
