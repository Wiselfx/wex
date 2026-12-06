import Foundation

/// Link settings read where links open.
enum LinkPolicy {
    static let opensAppsKey = "links.opensApps"

    /// Links with schemes other than `http`/`https` may open other apps (after a tap on
    /// the menu that says so). Off: refused, with only Copy offered.
    static var opensApps: Bool {
        UserDefaults.standard.object(forKey: opensAppsKey) as? Bool ?? true
    }
}
