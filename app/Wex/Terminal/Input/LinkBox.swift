import Foundation
import Ghostty

/// A ``LinkTarget`` as an edit menu configuration identifier.
final class LinkBox: NSObject, NSCopying {
    let link: LinkTarget

    init(_ link: LinkTarget) {
        self.link = link
    }

    func copy(with zone: NSZone? = nil) -> Any { self }
}
