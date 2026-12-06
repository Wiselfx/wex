import Foundation
import WexProtocol

/// Handoff for the terminal on screen: another device signed in to the same account can
/// continue it. Saved servers have per-device IDs, so the activity names the server by
/// address and the receiver looks it up among its own saved servers.
enum TerminalActivity {
    static let type = "dev.wex.terminal"
    private static let addressKey = "address"
    private static let blockKey = "block"

    static func describe(_ activity: NSUserActivity, host: SavedHost, block: BlockInfo) {
        activity.title = block.displayName.isEmpty ? host.name : "\(block.displayName) – \(host.name)"
        activity.isEligibleForHandoff = true
        activity.isEligibleForSearch = false
        activity.userInfo = [addressKey: host.url.absoluteString, blockKey: block.id.rawValue]
    }

    /// The terminal request for a continued activity; nil when the server is not saved here.
    @MainActor static func request(from activity: NSUserActivity, hosts: [SavedHost]) -> TerminalRequest? {
        guard let address = activity.userInfo?[addressKey] as? String,
              let host = hosts.first(where: { $0.url.absoluteString == address }),
              let block = (activity.userInfo?[blockKey] as? String).flatMap(BlockID.init)
        else { return nil }
        return TerminalRequest(host: host.id, block: block)
    }
}
