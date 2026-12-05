import Testing
@testable import WexProtocol

@Suite("Data frames match the server's encoding")
struct DataFrameFixtureTests {
    @Test(arguments: [
        ("server-snapshot-begin", ServerFrame.snapshotBegin(offset: 1_234_567_890_123, length: 39_217_152, compression: .deflate)),
        ("server-snapshot-chunk", .snapshotChunk([0xde, 0xad, 0xbe, 0xef])),
        ("server-snapshot-end", .snapshotEnd),
        ("server-output", .output(offset: 4096, bytes: Array("\u{1b}[1mhi\u{1b}[0m \u{1f680}\r\n".utf8))),
        ("server-size", .size(offset: 8192, cols: 120, rows: 40)),
        ("server-exited", .exited(code: -2)),
    ])
    func serverFrame(name: String, frame: ServerFrame) throws {
        let bytes = try Fixtures.bytes("data/\(name).bin")
        #expect(try ServerFrame(decoding: bytes) == frame)
        #expect(frame.encoded == bytes)
    }

    @Test(arguments: [
        ("client-input", ClientFrame.input(Array("ls -la\r".utf8))),
        ("client-resize", .resize(cols: 100, rows: 30, cellWidthPx: 18, cellHeightPx: 36)),
        ("client-resync", .resync),
    ])
    func clientFrame(name: String, frame: ClientFrame) throws {
        let bytes = try Fixtures.bytes("data/\(name).bin")
        #expect(frame.encoded == bytes)
        #expect(try ClientFrame(decoding: bytes) == frame)
    }

    @Test func rejectsMalformedFrames() {
        #expect(throws: FrameError.empty) { try ServerFrame(decoding: []) }
        #expect(throws: FrameError.unknownKind(0x7f)) { try ServerFrame(decoding: [0x7f]) }
        #expect(throws: FrameError.truncated(kind: FrameKind.output)) { try ServerFrame(decoding: [FrameKind.output, 1, 2]) }
        #expect(throws: FrameError.unknownCompression(9)) {
            try ServerFrame(decoding: [FrameKind.snapshotBegin] + [UInt8](repeating: 0, count: 16) + [9])
        }
    }
}
