import Foundation

/// A forwarded port's page to show in the in-app browser.
struct ForwardedPage: Identifiable, Hashable {
    let target: ForwardTarget
    let url: URL
    var id: ForwardTarget { target }
}
