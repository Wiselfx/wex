import Foundation

enum TailnetError: LocalizedError {
    case loginRequired
    case approvalRequired
    case failed(String)
    case timedOut

    var errorDescription: String? {
        switch self {
        case .loginRequired: String(localized: "Tailnet login required. Tailnet settings: Log In.")
        case .approvalRequired: String(localized: "The tailnet asks an admin to approve this device.")
        case let .failed(message): String(localized: "Tailnet failed: \(message)")
        case .timedOut: String(localized: "Tailnet not running after 20 s.")
        }
    }
}
