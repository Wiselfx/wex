import Foundation

enum TailnetState: Equatable {
    case off
    case starting
    /// Login pending: open the URL and approve the device.
    case needsLogin(URL)
    /// Running as `name` (MagicDNS).
    case running(name: String)
    case failed(String)

    var isRunning: Bool {
        if case .running = self { true } else { false }
    }
}
