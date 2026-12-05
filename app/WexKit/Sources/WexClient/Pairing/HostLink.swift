import Foundation

/// A server to add, from a QR code or a link: `wex://add?url=URL&name=NAME`, as printed by
/// `wex-server pair`, or a bare `https://` address.
public struct HostLink: Hashable, Sendable, Identifiable {
    public var url: URL
    public var name: String
    public var id: String { "\(url.absoluteString) \(name)" }

    public init?(_ link: URL) {
        let components = URLComponents(url: link, resolvingAgainstBaseURL: false)
        switch link.scheme?.lowercased() {
        case "wex":
            guard link.host() == "add",
                  let address = components?.queryItems?.first(where: { $0.name == "url" })?.value,
                  let url = URL(string: address), Self.isServer(url) else { return nil }
            self.url = url
            let name = components?.queryItems?.first(where: { $0.name == "name" })?.value ?? ""
            self.name = Self.clean(name).isEmpty ? (url.host() ?? address) : Self.clean(name)
        case "http", "https":
            guard Self.isServer(link) else { return nil }
            url = link
            name = link.host() ?? link.absoluteString
        default:
            return nil
        }
    }

    /// Text from a QR code.
    public init?(scanned text: String) {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        self.init(url)
    }

    /// A tailnet name: connect through the in-app tailnet node.
    public var isTailnet: Bool {
        url.host()?.lowercased().hasSuffix(".ts.net") ?? false
    }

    private static func isServer(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased()) && !(url.host() ?? "").isEmpty
            && url.user == nil && url.password == nil
    }

    /// Without control characters, at most 64 characters.
    private static func clean(_ name: String) -> String {
        String(name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(64).map(Character.init))
            .trimmingCharacters(in: .whitespaces)
    }
}
