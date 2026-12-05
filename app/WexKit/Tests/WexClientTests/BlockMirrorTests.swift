import Foundation
import Testing
import WexProtocol
@testable import WexClient

/// Replays a stream recorded from the Rust server (snapshot chunks deflated by the server's
/// own code, with live output, a resize and an exit interleaved mid-history).
@Suite("Block mirror")
struct BlockMirrorTests {
    struct Meta: Decodable {
        let cols: UInt16
        let rows: UInt16
        let offset: UInt64
        let exit_code: Int32
        let title: String
    }

    static let directory = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "protocol/fixtures/stream")

    func recording() throws -> (frames: [ServerFrame], text: String, meta: Meta) {
        let bin = [UInt8](try Data(contentsOf: Self.directory.appending(path: "attach.bin")))
        var frames: [ServerFrame] = []
        var at = 0
        while at < bin.count {
            let length = bin[at..<at + 4].reversed().reduce(0) { $0 << 8 | Int($1) }
            frames.append(try ServerFrame(decoding: Array(bin[at + 4..<at + 4 + length])))
            at += 4 + length
        }
        let text = try String(contentsOf: Self.directory.appending(path: "attach.txt"), encoding: .utf8)
        let meta = try JSONDecoder().decode(Meta.self, from: Data(contentsOf: Self.directory.appending(path: "attach.json")))
        return (frames, text, meta)
    }

    @Test func endsIdenticalToTheServer() throws {
        let (frames, expected, meta) = try recording()
        let mirror = BlockMirror()
        var replaced = 0
        var usableBeforeEnd = false
        for frame in frames {
            let changes = try mirror.apply(frame)
            if changes.contains(.terminalReplaced) { replaced += 1 }
            if mirror.terminal != nil, case .snapshotChunk = frame, mirror.isRestoringHistory { usableBeforeEnd = true }
            // A render loop restores a little history per frame.
            try mirror.restoreHistory(maxSteps: 2)
        }
        while try mirror.restoreHistory(maxSteps: 8) {}

        #expect(replaced == 1)
        #expect(usableBeforeEnd, "the screen was live before history finished")
        let terminal = try #require(mirror.terminal)
        #expect(terminal.cols == meta.cols && terminal.rows == meta.rows)
        #expect(terminal.title == meta.title)
        #expect(mirror.offset == meta.offset)
        #expect(mirror.exitCode == meta.exit_code)
        #expect(try mirror.plainText() == expected)
    }

    @Test func restoresWithoutRenderLoopHelp() throws {
        // History restore driven only after the stream ends also converges.
        let (frames, expected, _) = try recording()
        let mirror = BlockMirror()
        for frame in frames { try mirror.apply(frame) }
        while try mirror.restoreHistory(maxSteps: .max) {}
        #expect(try mirror.plainText() == expected)
    }

    @Test func detectsGaps() throws {
        let (frames, _, _) = try recording()
        let mirror = BlockMirror()
        var sawGap = false
        for frame in frames {
            var frame = frame
            if case let .output(offset, bytes) = frame { frame = .output(offset: offset + 1, bytes: bytes) }
            do {
                try mirror.apply(frame)
            } catch {
                if case .gap = error as BlockMirrorError { sawGap = true; break }
                throw error
            }
        }
        #expect(sawGap)
    }

    @Test func rejectsChunksWithoutBegin() {
        let mirror = BlockMirror()
        #expect(throws: BlockMirrorError.self) { try mirror.apply(.snapshotChunk([1, 2, 3])) }
    }

    @Test func resyncKeepsTheOldScreenUntilTheNewOneIsReady() throws {
        let (frames, _, _) = try recording()
        let mirror = BlockMirror()
        for frame in frames { try mirror.apply(frame) }
        let first = try #require(mirror.terminal)
        guard case .snapshotBegin = frames[0], case .snapshotChunk = frames[1] else {
            Issue.record("unexpected fixture layout")
            return
        }
        try mirror.apply(frames[0])
        #expect(mirror.terminal === first)
        let changes = try mirror.apply(frames[1])
        #expect(changes.contains(.terminalReplaced))
        #expect(mirror.terminal !== first)
    }

    @Test func widthChangeDuringHistoryAsksForResync() throws {
        let (frames, _, _) = try recording()
        let mirror = BlockMirror()
        var asked = false
        var liveAfterwards = false
        for frame in frames {
            let changes = try mirror.apply(frame)
            if case .output = frame, mirror.isRestoringHistory, !asked {
                // Another client (or a rotation) changes the width mid-restore.
                let resize = ServerFrame.size(offset: mirror.offset, cols: 80, rows: 16)
                asked = try mirror.apply(resize).contains(.resyncNeeded)
                #expect(!mirror.isRestoringHistory)
            } else if asked, changes.contains(.content) {
                liveAfterwards = true
            }
        }
        #expect(asked)
        #expect(liveAfterwards, "live output keeps flowing while waiting for the new snapshot")
        #expect(try mirror.plainText().hasSuffix("$ exit"))
    }

    @Test func smallSnapshotRestoredBeforeItsEndFrame() throws {
        let snapshot = [UInt8](try Data(contentsOf: Self.directory
            .deletingLastPathComponent().appending(path: "snapshot/small.snap")))
        let mirror = BlockMirror()
        try mirror.apply(.snapshotBegin(offset: 0, length: UInt64(snapshot.count), compression: .none))
        try mirror.apply(.snapshotChunk(snapshot))
        // The whole snapshot is buffered, so the render loop finishes before snapshotEnd.
        while try mirror.restoreHistory(maxSteps: 4) {}
        #expect(!mirror.isRestoringHistory)
        try mirror.apply(.snapshotEnd)
        try mirror.apply(.output(offset: 0, bytes: Array("!".utf8)))
        #expect(try mirror.plainText().hasSuffix("echo done!"))
    }
}
