import Foundation
import Testing
@testable import WexProtocol

@Suite("Block names")
struct BlockNameTests {
    func block(name: String = "", title: String = "", pwd: String = "/home/me/project", process: String) throws -> BlockInfo {
        let json: [String: Any] = [
            "id": "block:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e2f", "command": ["/bin/zsh", "-l"], "name": name, "title": title,
            "pwd": pwd, "process": process, "cols": 80, "rows": 24, "state": "running", "created_at": 0,
        ]
        return try JSONDecoder().decode(BlockInfo.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func shellTitleGivesWayWhenPreferred() throws {
        let b = try block(title: "me@host:~/project", process: "zsh")
        #expect(b.displayName == "me@host:~/project")
        #expect(b.displayName(preferringGenerated: true) == "zsh · project")
    }

    @Test func programTitleStays() throws {
        let b = try block(title: "notes.md - NVIM", process: "nvim")
        #expect(b.displayName(preferringGenerated: true) == "notes.md - NVIM")
    }

    @Test func givenNameAlwaysWins() throws {
        let b = try block(name: "server", title: "me@host", process: "zsh")
        #expect(b.displayName(preferringGenerated: true) == "server")
    }

    @Test func loginShellCountsAsShell() throws {
        let b = try block(title: "prompt", pwd: "/", process: "-bash")
        #expect(b.displayName(preferringGenerated: true) == "-bash · /")
    }

    @Test func noTitleNoProcess() throws {
        let b = try block(pwd: "", process: "")
        #expect(b.displayName == "zsh")
    }
}
