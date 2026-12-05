import Foundation
import Testing
@testable import WexClient

@Suite("Tailnet status")
struct TailnetStatusTests {
    @Test func running() throws {
        let json = Data(#"{"BackendState": "Running", "AuthURL": "", "Self": {"DNSName": "wex-iphone.tail1234.ts.net.", "UserID": 42}, "User": null}"#.utf8)
        let status = try TailnetStatus(json: json)
        #expect(status.backend == .running)
        #expect(status.authURL == nil)
        #expect(status.dnsName == "wex-iphone.tail1234.ts.net")
    }

    @Test func loginPending() throws {
        let json = Data(#"{"BackendState": "NeedsLogin", "AuthURL": "https://login.tailscale.com/a/abc", "Self": null}"#.utf8)
        let status = try TailnetStatus(json: json)
        #expect(status.backend == .needsLogin)
        #expect(status.authURL == URL(string: "https://login.tailscale.com/a/abc"))
        #expect(status.dnsName == nil)
    }

    @Test func unknownState() throws {
        let status = try TailnetStatus(json: Data(#"{"BackendState": "InUseOtherUser"}"#.utf8))
        #expect(status.backend == .other("InUseOtherUser"))
    }
}
