#if os(macOS) || os(Linux)
// Launches a server process, which iOS can't do; runs on macOS and Linux hosts.
import Foundation
import Testing
import WexProtocol
@testable import WexClient

/// The Swift client against a real Rust server: control, data, snapshot restore and live I/O.
@Suite("End to end with wex-server", .enabled(if: TestServer.isAvailable, "build the server first: cargo build -p wex-server"))
struct EndToEndTests {
    /// Applies frames to the mirror until `done` holds.
    func pump(
        _ frames: inout AsyncThrowingStream<ServerFrame, any Error>.Iterator,
        into mirror: BlockMirror,
        timeout: Duration = .seconds(10),
        until done: (BlockMirror) throws -> Bool
    ) async throws {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if mirror.terminal != nil, try done(mirror) { return }
            guard let frame = try await frames.next() else { break }
            let changes = try mirror.apply(frame)
            #expect(!changes.contains(.resyncNeeded))
            try mirror.restoreHistory(maxSteps: 4)
        }
        Issue.record("timed out; screen: \((try? mirror.plainText()) ?? "<none>")")
        throw ClientError.disconnected("timeout")
    }

    @Test func shellSessionThroughTheSwiftClient() async throws {
        let server = try await TestServer()
        let control = try ControlClient(endpoint: server.endpoint)
        let hello = try await control.connect(as: Software(name: "wex-tests", version: "0"))
        #expect(hello.apiRevision == Wire.apiRevision)

        var events = control.events.makeAsyncIterator()
        let info = try await control.call(.blockCreate(BlockCreate(cols: 80, rows: 24)), returning: BlockInfo.self)
        #expect(await events.next() == .blockCreated(info.id))

        let size = TerminalSize(cols: 50, rows: 20, cellWidthPx: 17, cellHeightPx: 36)
        let attach = try await control.call(.blockAttach(BlockAttach(block: info.id, size: size)), returning: AttachResult.self)
        let data = try DataConnection(endpoint: server.endpoint, attach: attach)
        await data.start()
        var frames = data.frames.makeAsyncIterator()
        let mirror = BlockMirror()
        try await pump(&frames, into: mirror) { _ in true }
        let terminal = try #require(mirror.terminal)
        #expect(terminal.cols == 50 && terminal.rows == 20, "snapshot taken at the attach size")

        let started = ContinuousClock.now
        try await data.send(.input(Array("echo swift-$((6*7))\r".utf8)))
        try await pump(&frames, into: mirror) { try $0.plainText().contains("swift-42") }
        print("input -> output through the Swift client: \(ContinuousClock.now - started)")

        try await data.send(.resize(cols: 64, rows: 18, cellWidthPx: 17, cellHeightPx: 36))
        try await data.send(.input(Array("stty size\r".utf8)))
        try await pump(&frames, into: mirror) { try $0.plainText().contains("18 64") }
        #expect(terminal.cols == 64 && terminal.rows == 18)

        try await data.send(.input(Array("exit 5\r".utf8)))
        try await pump(&frames, into: mirror) { $0.exitCode != nil }
        #expect(mirror.exitCode == 5)

        _ = try await control.call(.blockClose(BlockClose(block: info.id)), returning: EmptyResult.self)
        var sawClosed = false
        while let event = await events.next() {
            if event == .blockClosed(info.id) { sawClosed = true; break }
        }
        #expect(sawClosed)
        await data.close()
        await control.close()
    }

    @Test func uploadsLandAtTheReturnedPath() async throws {
        let server = try await TestServer()
        let control = try ControlClient(endpoint: server.endpoint)
        _ = try await control.connect(as: Software(name: "wex-tests", version: "0"))
        let info = try await control.call(.blockCreate(BlockCreate(cols: 80, rows: 24)), returning: BlockInfo.self)
        let file = FileManager.default.temporaryDirectory.appending(path: "wex-upload-\(UInt32.random(in: 0...UInt32.max)).txt")
        let bytes = Data("hello from swift".utf8)
        try bytes.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let reservation = try await control.call(
            .blockUpload(BlockUpload(block: info.id, name: "note 1.txt", size: UInt64(bytes.count))),
            returning: UploadResult.self
        )
        #expect(reservation.path.hasSuffix("/note 1.txt"))
        try await Uploader(endpoint: server.endpoint).upload(file, to: reservation)
        #expect(try Data(contentsOf: URL(filePath: reservation.path)) == bytes)
        await #expect(throws: ClientError.uploadFailed(403)) {
            try await Uploader(endpoint: server.endpoint).upload(file, to: reservation)
        }
        await control.close()
    }

    @Test func downloadsFetchTheNamedFile() async throws {
        let server = try await TestServer()
        let control = try ControlClient(endpoint: server.endpoint)
        _ = try await control.connect(as: Software(name: "wex-tests", version: "0"))
        let info = try await control.call(.blockCreate(BlockCreate(cols: 80, rows: 24)), returning: BlockInfo.self)
        let source = FileManager.default.temporaryDirectory.appending(path: "wex-download-\(UInt32.random(in: 0...UInt32.max)).txt")
        try Data("served".utf8).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let reservation = try await control.call(
            .blockDownload(BlockDownload(block: info.id, path: source.path)), returning: DownloadResult.self
        )
        #expect(reservation.size == 6)
        let destination = source.deletingLastPathComponent().appending(path: "copy-\(source.lastPathComponent)")
        defer { try? FileManager.default.removeItem(at: destination) }
        try await Downloader(endpoint: server.endpoint).download(reservation, to: destination)
        #expect(try Data(contentsOf: destination) == Data("served".utf8))
        let same = try await control.call(
            .blockDownload(BlockDownload(block: info.id, path: source.path, ifNoneMatch: reservation.version)),
            returning: DownloadResult.self
        )
        #expect(same.notModified)
        await control.close()
    }

    @Test func tunnelsReachLoopbackPorts() async throws {
        let server = try await TestServer()
        // The server's own loopback TCP listener stands in for a program's port. Keep-alive:
        // swift-corelibs-foundation drops data that arrives just before a close.
        let port = try #require(server.endpoint.baseURL.port.flatMap { UInt16(exactly: $0) })
        let tunnel = try TunnelSocket(endpoint: server.endpoint, port: port)
        try await tunnel.send(Data("GET /api/health HTTP/1.1\r\nHost: localhost\r\n\r\n".utf8))
        var response = Data()
        while !String(decoding: response, as: UTF8.self).contains("wex-server"), let bytes = try await tunnel.receive() {
            response.append(bytes)
        }
        #expect(String(decoding: response, as: UTF8.self).hasPrefix("HTTP/1.1 200"))
        tunnel.close()
    }

    @Test func serverErrorsSurfaceAsTypedErrors() async throws {
        let server = try await TestServer()
        let control = try ControlClient(endpoint: server.endpoint)
        _ = try await control.connect(as: Software(name: "wex-tests", version: "0"))
        let missing = try #require(BlockID("block:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e2f"))
        do {
            _ = try await control.call(.blockGet(BlockRef(block: missing)), returning: BlockInfo.self)
            Issue.record("expected an error")
        } catch let ClientError.server(error) {
            #expect(error.code == .notFound)
        }
        await control.close()
    }
}
#endif
