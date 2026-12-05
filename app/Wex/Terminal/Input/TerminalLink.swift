import Foundation

/// A tappable link in the terminal.
enum TerminalLink: Hashable {
    /// Opened by the system.
    case web(URL)
    /// A path or `file://` URL on the server's machine; downloaded for Quick Look.
    case file(String)
}

/// A ``TerminalLink`` as an edit menu configuration identifier.
final class LinkBox: NSObject, NSCopying {
    let link: TerminalLink

    init(_ link: TerminalLink) {
        self.link = link
    }

    func copy(with zone: NSZone? = nil) -> Any { self }
}
