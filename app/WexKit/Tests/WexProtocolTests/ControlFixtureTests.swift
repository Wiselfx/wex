import Foundation
import Testing
@testable import WexProtocol

@Suite("Control messages match the server's encoding")
struct ControlFixtureTests {
    let block = BlockID(Fixtures.blockID.raw)

    func encode(_ request: ControlRequest) throws -> Data {
        try Fixtures.canonicalJSON(try JSONEncoder().encode(request))
    }

    @Test func requestsEncodeExactly() throws {
        let block = try #require(block)
        let cases: [(String, ControlRequest)] = [
            ("request-hello", .init(id: 1, call: .hello(Hello(client: Software(name: "wex-ios", version: "0.1.0"))))),
            ("request-block-list", .init(id: 2, call: .blockList)),
            ("request-block-create", .init(id: 3, call: .blockCreate(BlockCreate(cwd: "/home/me", env: ["LANG": "en_US.UTF-8"], cols: 80, rows: 24, idempotencyKey: "0198c3a2-7e41-7d2a-9f00-3c5b2a1d4e6f")))),
            ("request-block-attach", .init(id: 4, call: .blockAttach(BlockAttach(block: block, size: TerminalSize(cols: 46, rows: 30, cellWidthPx: 17, cellHeightPx: 36))))),
            ("request-block-rename", .init(id: 9, call: .blockRename(BlockRename(block: block, name: "build")))),
            ("request-block-upload", .init(id: 10, call: .blockUpload(BlockUpload(block: block, name: "shot.png", size: 48213)))),
            ("request-block-download", .init(id: 11, call: .blockDownload(BlockDownload(block: block, path: "src/main.rs")))),
            ("request-block-close-undoable", .init(id: 13, call: .blockClose(BlockClose(block: block, undoableForSecs: 60)))),
            ("request-block-undo-close", .init(id: 14, call: .blockUndoClose)),
            ("request-block-write", .init(id: 15, call: .blockWrite(BlockWrite(block: block, data: "make test\r")))),
        ]
        for (name, request) in cases {
            let expected = try Fixtures.canonicalJSON(try Fixtures.data("control/\(name).json"))
            #expect(try encode(request) == expected, "\(name)")
        }
    }

    @Test func helloResponse() throws {
        let data = try Fixtures.data("control/response-hello.json")
        guard case .response(let id, .success(let raw)) = try ServerMessage.parse(data) else {
            Issue.record("not a successful response")
            return
        }
        #expect(id == 1)
        let hello = try ServerMessage.decodeResult(HelloResult.self, from: raw)
        #expect(hello.apiRevision == Wire.apiRevision)
        #expect(hello.snapshotFormat == Wire.snapshotFormat)
        #expect(hello.seq == 17)
        #expect(hello.limits.scrollbackBytes == 64 << 20)
        #expect(hello.hostname == "devbox")
        #expect(hello.instance == "5b0f3c1e-8a2d-4f61-9c47-2e9d1a7b6c30")
    }

    @Test func uploadResponse() throws {
        guard case .response(10, .success(let raw)) = try ServerMessage.parse(try Fixtures.data("control/response-block-upload.json")) else {
            Issue.record("not a successful response")
            return
        }
        let upload = try ServerMessage.decodeResult(UploadResult.self, from: raw)
        #expect(upload.url == "/api/upload")
        #expect(upload.ticket == "9a1b2c3d4e5f60718293a4b5c6d7e8f9")
        #expect(upload.path.hasSuffix("/shot.png"))
    }

    @Test func downloadResponses() throws {
        guard case .response(11, .success(let raw)) = try ServerMessage.parse(try Fixtures.data("control/response-block-download.json")) else {
            Issue.record("not a successful response")
            return
        }
        let download = try ServerMessage.decodeResult(DownloadResult.self, from: raw)
        #expect(download.name == "main.rs" && download.size == 2048 && download.modifiedMS == 1764950400000)
        #expect(download.ticket != nil && download.url == "/api/download" && !download.notModified)
        guard case .response(12, .success(let same)) = try ServerMessage.parse(try Fixtures.data("control/response-block-download-not-modified.json")) else {
            Issue.record("not a successful response")
            return
        }
        let current = try ServerMessage.decodeResult(DownloadResult.self, from: same)
        #expect(current.notModified && current.ticket == nil)
    }

    @Test func blockResponses() throws {
        guard case .response(_, .success(let raw)) = try ServerMessage.parse(try Fixtures.data("control/response-block-list.json")) else {
            Issue.record("not a successful response")
            return
        }
        let list = try ServerMessage.decodeResult(BlockListResult.self, from: raw)
        let info = try #require(list.blocks.first)
        #expect(info.id == block)
        #expect(info.command == ["/bin/bash", "-l"])
        #expect(info.state == .exited)
        #expect(info.exitCode == 0)
        #expect(info.cols == 120 && info.rows == 40)
        #expect(info.name == "notes" && info.displayName == "notes")
        #expect(info.process == "vim")
        #expect(info.activity == Activity(state: .blocked, need: .permission, app: "claude-code", message: "Approve edit?", progress: 40, since: 1_764_936_100_000))
        #expect(info.ports == [5173, 8080])

        guard case .response(_, .success(let attachRaw)) = try ServerMessage.parse(try Fixtures.data("control/response-attach.json")) else {
            Issue.record("not a successful response")
            return
        }
        let attach = try ServerMessage.decodeResult(AttachResult.self, from: attachRaw)
        #expect(attach.path == Wire.dataPath)
        #expect(attach.ticket.count == 32)
    }

    @Test func errorResponse() throws {
        let message = try ServerMessage.parse(try Fixtures.data("control/response-error.json"))
        guard case .response(6, .failure(let error)) = message else {
            Issue.record("expected error response, got \(message)")
            return
        }
        #expect(error.code == .notFound)
        #expect(error.message == "no such block")
    }

    @Test func events() throws {
        let block = try #require(block)
        guard case .event(18, let exited) = try ServerMessage.parse(try Fixtures.data("control/event-block-exited.json")) else {
            Issue.record("expected event 18")
            return
        }
        #expect(exited == .blockExited(block, exitCode: 130))
        guard case .event(19, let updated) = try ServerMessage.parse(try Fixtures.data("control/event-block-updated.json")) else {
            Issue.record("expected event 19")
            return
        }
        #expect(updated == .blockUpdated(block))
        guard case .event(20, let notification) = try ServerMessage.parse(try Fixtures.data("control/event-block-notification.json")) else {
            Issue.record("expected event 20")
            return
        }
        #expect(notification == .blockNotification(block, title: "Claude Code", body: "Waiting for input"))
        guard case .event(23, .blockFocus(block)) = try ServerMessage.parse(try Fixtures.data("control/event-block-focus.json")) else {
            Issue.record("block.focus did not decode")
            return
        }
        guard case .event(21, .blockBell(block)) = try ServerMessage.parse(try Fixtures.data("control/event-block-bell.json")) else {
            Issue.record("expected event 21")
            return
        }
        let future = Data(#"{"seq":20,"event":"block.renamed","data":{}}"#.utf8)
        guard case .event(20, .unknown("block.renamed")) = try ServerMessage.parse(future) else {
            Issue.record("unknown events must not fail parsing")
            return
        }
    }

    @Test func blockIDValidation() {
        #expect(BlockID("session:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e2f") == nil)
        #expect(BlockID("block:short") == nil)
        #expect(BlockID(Fixtures.blockID.raw)?.description == Fixtures.blockID.raw)
    }
}
