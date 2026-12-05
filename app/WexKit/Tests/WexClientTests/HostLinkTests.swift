import Foundation
import Testing
import WexClient

@Suite("Host links")
struct HostLinkTests {
    @Test func readsWhatPairPrints() throws {
        let link = try #require(HostLink(scanned: "wex://add?url=https%3A%2F%2Fwex.tail1234.ts.net&name=Studio%20Mac"))
        #expect(link.url.absoluteString == "https://wex.tail1234.ts.net")
        #expect(link.name == "Studio Mac")
        #expect(link.isTailnet)
    }

    @Test func namesDefaultToTheHost() throws {
        let link = try #require(HostLink(scanned: "wex://add?url=http%3A%2F%2F192.168.1.5%3A7650"))
        #expect(link.name == "192.168.1.5")
        #expect(!link.isTailnet)
        #expect(HostLink(scanned: "https://wex.tail1234.ts.net")?.name == "wex.tail1234.ts.net")
    }

    @Test func rejectsOtherLinks() {
        #expect(HostLink(scanned: "wex://add?url=javascript%3Aalert(1)") == nil)
        #expect(HostLink(scanned: "wex://remove?url=https%3A%2F%2Fa.b") == nil)
        #expect(HostLink(scanned: "https://user:pass@a.b") == nil)
        #expect(HostLink(scanned: "ftp://a.b") == nil)
        #expect(HostLink(scanned: "hello") == nil)
    }

    @Test func namesLoseControlCharacters() throws {
        let link = try #require(HostLink(scanned: "wex://add?url=https%3A%2F%2Fa.ts.net&name=A%1B%5B31mB"))
        #expect(link.name == "A[31mB")
    }
}
