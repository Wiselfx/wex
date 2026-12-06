import Foundation
import Testing
@testable import Ghostty

@Suite("Link targets")
struct LinkTargetTests {
    @Test func webLinksNeedAHost() {
        #expect(LinkTarget("https://example.com/a?b=1") == .web(URL(string: "https://example.com/a?b=1")!))
        #expect(LinkTarget("http:///path") == .refused("http:///path", .noHost))
        #expect(LinkTarget("not a link") == .refused("not a link", .hiddenCharacters))
        #expect(LinkTarget("nolink") == .refused("nolink", .notALink))
    }

    @Test func appLinksNeedATargetAndASafeScheme() {
        #expect(LinkTarget("mailto:me@example.com") == .app(URL(string: "mailto:me@example.com")!))
        #expect(LinkTarget("mailto:") == .refused("mailto:", .noTarget))
        #expect(LinkTarget("mailto:nobody?subject=x") == .refused("mailto:nobody?subject=x", .noTarget))
        #expect(LinkTarget("tel:+15551234") == .app(URL(string: "tel:+15551234")!))
        #expect(LinkTarget("tel:?x") == .refused("tel:?x", .noTarget))
        #expect(LinkTarget("vscode://file/a.swift") == .app(URL(string: "vscode://file/a.swift")!))
        #expect(LinkTarget("javascript:alert(1)") == .refused("javascript:alert(1)", .unsafeScheme))
        #expect(LinkTarget("data:text/html,x") == .refused("data:text/html,x", .unsafeScheme))
    }

    @Test func hiddenCharactersRefuseTheLink() {
        for text in ["https://exa\u{200B}mple.com", "https://example.com/\u{202E}gpj.exe", "https://a.com\nhttps://b.com", "https://a.com/\u{7}"] {
            #expect(LinkTarget(text) == .refused(text, .hiddenCharacters))
        }
    }

    @Test func loopbackLinksAreTheServers() {
        #expect(LinkTarget("http://localhost:3000/x") == .serverLocal(port: 3000, url: URL(string: "http://localhost:3000/x")!))
        #expect(LinkTarget("http://127.0.0.1/") == .serverLocal(port: 80, url: URL(string: "http://127.0.0.1/")!))
        #expect(LinkTarget("https://[::1]:8443") == .serverLocal(port: 8443, url: URL(string: "https://[::1]:8443")!))
        #expect(LinkTarget("http://app.localhost:5173") == .serverLocal(port: 5173, url: URL(string: "http://app.localhost:5173")!))
    }

    @Test func otherSchemesOpenApps() {
        #expect(LinkTarget("mailto:a@b.c") == .app(URL(string: "mailto:a@b.c")!))
        #expect(LinkTarget("vscode://file/x") == .app(URL(string: "vscode://file/x")!))
    }

    @Test func filesStayPaths() {
        #expect(LinkTarget("file:///etc/hosts") == .file("file:///etc/hosts"))
        #expect(LinkTarget("./src/main.rs", isPath: true) == .file("./src/main.rs"))
    }

    @Test func rebasingKeepsPathAndQuery() {
        let url = LinkTarget.rebased(URL(string: "http://user:pw@localhost:3000/a/b?c=1#d")!, onto: URL(string: "http://127.0.0.1:49152/")!)
        #expect(url.absoluteString == "http://127.0.0.1:49152/a/b?c=1#d")
    }
}
