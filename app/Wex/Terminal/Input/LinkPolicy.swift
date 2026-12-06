import Foundation

/// Link settings read where links open.
enum LinkPolicy {
    /// Links that open other apps (schemes other than `http`/`https`).
    enum AppLinks: String, CaseIterable, Identifiable {
        /// A tap offers the link, saying it opens another app.
        case ask
        /// A tap opens the other app at once.
        case always
        /// Refused; only Copy is offered.
        case never

        var id: Self { self }
    }

    static let appLinksKey = "links.appLinks"
    /// The earlier on/off setting, read once when the new one is unset.
    private static let legacyKey = "links.opensApps"

    static var appLinks: AppLinks {
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: appLinksKey), let value = AppLinks(rawValue: raw) { return value }
        if let legacy = defaults.object(forKey: legacyKey) as? Bool { return legacy ? .ask : .never }
        return .ask
    }
}
