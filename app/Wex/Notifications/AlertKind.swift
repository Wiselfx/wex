import Foundation
import WexProtocol

/// What a program reports. Each kind has its own switches, stored in user defaults:
/// shown in lists, notifies, counts toward the app icon badge, plays a sound.
enum AlertKind: String, CaseIterable, Identifiable {
    /// A program waits for permission, an answer or a password.
    case waiting
    case failed
    case done
    case working
    /// A program asked for a notification (OSC 9, OSC 777). Notifies and sounds only.
    case message

    init?(_ state: Activity.State) {
        switch state {
        case .blocked: self = .waiting
        case .error: self = .failed
        case .done: self = .done
        case .working: self = .working
        case .idle: return nil
        }
    }

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .waiting: "Waiting for Input"
        case .failed: "Failed"
        case .done: "Done"
        case .working: "Working"
        case .message: "Program Notifications"
        }
    }

    /// Whether the kind has list and badge switches.
    var isStatus: Bool { self != .message }

    var listKey: String { "activity.\(rawValue).list" }
    var notifyKey: String { "activity.\(rawValue).notify" }
    var badgeKey: String { "activity.\(rawValue).badge" }
    var soundKey: String { "activity.\(rawValue).sound" }

    var defaultList: Bool { true }
    var defaultNotify: Bool { self != .working }
    var defaultBadge: Bool { isStatus && self != .working }
    /// Finishing and working are quiet by default.
    var defaultSound: Bool { self == .waiting || self == .failed || self == .message }

    var showsInList: Bool { flag(listKey, defaultList) }
    var notifies: Bool { flag(notifyKey, defaultNotify) }
    var badges: Bool { flag(badgeKey, defaultBadge) }
    var playsSound: Bool { flag(soundKey, defaultSound) }

    private func flag(_ key: String, _ fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }
}
