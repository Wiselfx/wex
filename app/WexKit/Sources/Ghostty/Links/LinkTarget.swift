import Foundation

/// What a link in the terminal points at, and whether it may be opened.
///
/// Links come from programs (OSC 8) and from text in rows, so they are untrusted: a target
/// with invisible or line-breaking characters is refused (it could hide a second target), a
/// web link needs a host, and a link to the server's own loopback is told apart so it can be
/// opened through a port forward instead of the phone's loopback.
public enum LinkTarget: Hashable, Sendable {
    /// `http`/`https` to a real host.
    case web(URL)
    /// `http`/`https` to the server's loopback (`localhost`, `127.0.0.1`, `[::1]`, `0.0.0.0`).
    case serverLocal(port: UInt16, url: URL)
    /// Another scheme (`mailto:`, `tel:`, an app's scheme): opens another app.
    case app(URL)
    /// A path or `file://` URL on the server's machine.
    case file(String)
    /// Not opened, and why.
    case refused(String, Refusal)

    public enum Refusal: Hashable, Sendable {
        /// Control, format (zero-width, bidirectional) or line-breaking characters.
        case hiddenCharacters
        case notALink
        /// A web link without a host.
        case noHost
        /// Nothing after the scheme, or a `mailto:` without an address.
        case noTarget
        /// A scheme that runs or embeds content (`javascript:`, `data:`, `vbscript:`).
        case unsafeScheme
    }

    private static let unsafeSchemes: Set<String> = ["javascript", "data", "vbscript", "blob"]

    private static let loopback: Set<String> = ["localhost", "127.0.0.1", "::1", "[::1]", "0.0.0.0"]

    /// Classifies a URL or path: `path` is true for a path found in text.
    public init(_ text: String, isPath: Bool = false) {
        if text.unicodeScalars.contains(where: Self.isHidden) {
            self = .refused(text, .hiddenCharacters)
            return
        }
        if isPath || text.lowercased().hasPrefix("file://") {
            self = .file(text)
            return
        }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), !scheme.isEmpty else {
            self = .refused(text, .notALink)
            return
        }
        guard scheme == "http" || scheme == "https" else {
            if Self.unsafeSchemes.contains(scheme) {
                self = .refused(text, .unsafeScheme)
                return
            }
            let target = text.dropFirst(scheme.count + 1).trimmingPrefix("//")
            let address = target.prefix { $0 != "?" && $0 != "#" }
            guard !target.isEmpty, scheme != "mailto" || address.contains("@"),
                  !["tel", "sms", "facetime"].contains(scheme) || !address.isEmpty
            else {
                self = .refused(text, .noTarget)
                return
            }
            self = .app(url)
            return
        }
        guard let host = url.host?.lowercased(), !host.isEmpty else {
            self = .refused(text, .noHost)
            return
        }
        if Self.loopback.contains(host) || host.hasSuffix(".localhost") {
            let port = url.port.flatMap { UInt16(exactly: $0) } ?? (scheme == "https" ? 443 : 80)
            self = .serverLocal(port: port, url: url)
        } else {
            self = .web(url)
        }
    }

    /// `url` with its scheme, host and port replaced to reach `base` (a forwarded port),
    /// keeping path, query and fragment.
    public static func rebased(_ url: URL, onto base: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let target = URLComponents(url: base, resolvingAgainstBaseURL: false)
        else { return base }
        components.scheme = target.scheme
        components.host = target.host
        components.port = target.port
        components.user = nil
        components.password = nil
        return components.url ?? base
    }

    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .spaceSeparator: true
        default: scalar.properties.isWhitespace
        }
    }
}
