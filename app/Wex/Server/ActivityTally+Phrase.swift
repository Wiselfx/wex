import Foundation
import WexProtocol

extension ActivityTally {
    /// The counts that are not zero as a list: "2 working, 1 waiting, and 3 unread". Nil when
    /// all are zero.
    var phrase: String? {
        var parts: [String] = []
        if working > 0 { parts.append(String(localized: "\(working) working")) }
        if waiting > 0 { parts.append(String(localized: "\(waiting) waiting")) }
        if failed > 0 { parts.append(String(localized: "\(failed) failed")) }
        if done > 0 { parts.append(String(localized: "\(done) done")) }
        if unread > 0 { parts.append(String(localized: "\(unread) unread")) }
        return parts.isEmpty ? nil : parts.formatted(.list(type: .and))
    }
}
