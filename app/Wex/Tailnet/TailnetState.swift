import Foundation

enum TailnetState: Equatable {
    case off
    case starting
    /// Login pending: open the URL and approve the device.
    case needsLogin(URL)
    /// Logged in; the tailnet's admin must approve the device.
    case needsApproval
    /// Running as `name` (MagicDNS).
    case running(name: String)
    case failed(String)

    var isRunning: Bool {
        if case .running = self { true } else { false }
    }
}
