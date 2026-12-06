import Foundation
import Testing
@testable import WexClient

@Suite("Server endpoint")
struct ServerEndpointTests {
    @Test func tunnelURLsNameTheTarget() throws {
        let endpoint = ServerEndpoint(baseURL: try #require(URL(string: "https://box.tail1.ts.net/")))
        #expect(endpoint.tunnelURL(port: 3000)?.absoluteString == "wss://box.tail1.ts.net/api/tunnel?port=3000")
        #expect(endpoint.tunnelURL(port: 80, host: "192.168.1.5")?.absoluteString == "wss://box.tail1.ts.net/api/tunnel?port=80&host=192.168.1.5")
        #expect(endpoint.tunnelURL(port: 80, host: "")?.absoluteString == "wss://box.tail1.ts.net/api/tunnel?port=80")
    }
}
