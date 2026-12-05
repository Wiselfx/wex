import Foundation

/// A forwarded port's page to show in the in-app browser.
struct ForwardedPage: Identifiable, Hashable {
    let port: UInt16
    let url: URL
    var id: UInt16 { port }
}
