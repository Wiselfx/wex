#if os(macOS) || os(Linux)
// Launches a server process, which iOS can't do; runs on macOS and Linux hosts.
import Foundation
import Testing
import WexProtocol
@testable import WexClient

@MainActor
@Suite("Block link reconnects", .enabled(if: TestServer.isAvailable, "build the server first: cargo build -p wex-server"))
struct BlockLinkTests {
    func eventually(_ what: String, timeout: Duration = .seconds(10), _ condition: () throws -> Bool) async throws {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if try condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("timed out waiting for \(what)")
        throw ClientError.disconnected("timeout")
    }

    func connect(_ server: TestServer) async throws -> (ControlClient, BlockInfo) {
        let control = try ControlClient(endpoint: server.endpoint)
        _ = try await control.connect(as: Software(name: "wex-tests", version: "0"))
        let info = try await control.call(.blockCreate(BlockCreate(cols: 80, rows: 24)), returning: BlockInfo.self)
        return (control, info)
    }

    let size = TerminalSize(cols: 60, rows: 20, cellWidthPx: 17, cellHeightPx: 36)

    func link(_ server: TestServer, _ control: ControlClient, _ block: BlockID) -> BlockLink {
        BlockLink(endpoint: server.endpoint, heartbeat: .seconds(1)) { size in
            try await control.call(.blockAttach(BlockAttach(block: block, size: size)), returning: AttachResult.self)
        }
    }

    @Test func survivesADroppedConnection() async throws {
        let server = try await TestServer()
        let (control, info) = try await connect(server)
        let link = link(server, control, info.id)
        var states: [BlockLinkState] = []
        link.onStateChange = { states.append($0) }
        let running = Task { await link.run(size: size) }

        try await eventually("live") { link.state == .live }
        link.send(Array("echo before-$((1+1))\r".utf8))
        try await eventually("output") { try link.mirror.plainText().contains("before-2") }
        let firstScreen = try #require(link.mirror.terminal)

        await link.dropConnection()
        try await eventually("a fresh snapshot after reconnecting") {
            link.state == .live && link.mirror.terminal !== firstScreen
        }
        #expect(states.contains { if case .reconnecting = $0 { true } else { false } })
        #expect(try link.mirror.plainText().contains("before-2"), "history came back with the snapshot")

        link.send(Array("echo after-$((2+2))\r".utf8))
        try await eventually("output after reconnecting") { try link.mirror.plainText().contains("after-4") }

        link.send(Array("exit 9\r".utf8))
        await running.value
        #expect(link.state == .exited(code: 9))
        await control.close()
    }

    @Test func inputSentWhileDownArrivesInOrder() async throws {
        let server = try await TestServer()
        let (control, info) = try await connect(server)
        let link = link(server, control, info.id)
        let running = Task { await link.run(size: size) }
        try await eventually("live") { link.state == .live }

        await link.dropConnection()
        try await eventually("down") { link.state != .live }
        link.send(Array("echo queued-".utf8))
        link.send(Array("$((3+4))\r".utf8))
        #expect(link.hasPendingInput)
        try await eventually("queued input after reconnecting") { try link.mirror.plainText().contains("queued-7") }
        #expect(!link.hasPendingInput)

        running.cancel()
        await running.value
        await control.close()
    }

    @Test func cancellingStopsPromptly() async throws {
        let server = try await TestServer()
        let (control, info) = try await connect(server)
        let link = link(server, control, info.id)
        let running = Task { await link.run(size: size) }
        try await eventually("live") { link.state == .live }
        running.cancel()
        await running.value
        await control.close()
    }

    @Test func stopsWhenTheBlockIsGone() async throws {
        let server = try await TestServer()
        let (control, info) = try await connect(server)
        _ = try await control.call(.blockClose(BlockClose(block: info.id)), returning: EmptyResult.self)
        let link = link(server, control, info.id)
        await link.run(size: size)
        #expect(link.state == .closed)
        await control.close()
    }
}
#endif
