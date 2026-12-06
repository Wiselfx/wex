import SwiftUI

/// The connection's trouble, as a glass capsule over the terminal: no network, or
/// reconnecting with the attempt and how long it has been down; once back, for a few
/// seconds, how long it was gone. Tapping it opens Connection Info. A clock runs only
/// while there is something to show.
struct ConnectionStrip: View {
    let server: ServerSession
    /// This terminal's stream is down.
    let isStreamDown: Bool
    let showInfo: () -> Void
    @State private var now = Date.now

    /// How long "back after" stays.
    private static let backShown: TimeInterval = 5
    /// Outages shorter than this pass without a "back after".
    private static let backThreshold: TimeInterval = 1

    var body: some View {
        let message = message(at: now)
        Group {
            if let message {
                Button(action: showInfo) {
                    Label(message.text, systemImage: message.symbol)
                        .font(.footnote.weight(.medium))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .padding(.horizontal, 12)
                        .frame(minHeight: 32)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityHint("Shows connection details.")
                .transition(.moving(.scale(scale: 0.85).combined(with: .opacity)))
            }
        }
        .animation(Motion.fading(Motion.notice), value: message?.symbol)
        .task(id: [server.downSince, server.recoveredAt, isStreamDown ? .distantPast : nil]) {
            while !Task.isCancelled {
                now = .now
                guard message(at: now) != nil else { return }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func message(at now: Date) -> (text: String, symbol: String)? {
        if isStreamDown || server.downSince != nil {
            if !server.isOnline {
                return (String(localized: "No network"), "wifi.slash")
            }
            var text = String(localized: "Reconnecting")
            if case let .reconnecting(attempt, _) = server.state, attempt > 1 {
                text += " · " + String(localized: "attempt \(attempt)")
            }
            if let downSince = server.downSince {
                text += " · " + Self.duration(now.timeIntervalSince(downSince))
            }
            return (text, "arrow.clockwise")
        }
        if let recovered = server.recoveredAt, server.lastOutage >= Self.backThreshold,
           now.timeIntervalSince(recovered) < Self.backShown {
            return (String(localized: "Back after \(Self.duration(server.lastOutage))"), "checkmark")
        }
        return nil
    }

    /// Seconds below a minute, then minutes and seconds.
    private static func duration(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(seconds, 0).rounded()).formatted(.units(allowed: [.minutes, .seconds], width: .narrow))
    }
}
