import Foundation
import Testing
import WexProtocol
@testable import Ghostty

/// The app must restore exactly what the server's libghostty encoded (same pinned Ghostty).
@Suite("Restoring server snapshots")
struct SnapshotStreamTests {
    static let fixtures = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "protocol/fixtures/snapshot")

    func fixture() throws -> (snapshot: [UInt8], text: String) {
        let snapshot = [UInt8](try Data(contentsOf: Self.fixtures.appending(path: "small.snap")))
        let text = try String(contentsOf: Self.fixtures.appending(path: "small.txt"), encoding: .utf8)
        return (snapshot, text)
    }

    @Test func restoresTheServerTerminalFromAwkwardChunks() throws {
        let (snapshot, expected) = try fixture()
        let stream = try SnapshotStream()
        var sizes = [1, 7, 4096, 13, 65_536, 3]
        var sent = 0
        var sawReadyBeforeEnd = false
        while sent < snapshot.count {
            let n = min(sizes.first ?? 1000, snapshot.count - sent)
            sizes.append(sizes.removeFirst())
            try stream.append(Array(snapshot[sent..<sent + n]))
            sent += n
            // At most one page per call, like a render loop would.
            try stream.advance(maxSteps: 1)
            if stream.state == .restoringHistory, sent < snapshot.count { sawReadyBeforeEnd = true }
        }
        stream.finishReceiving()
        while try stream.advance(maxSteps: 4) != .complete {}
        #expect(sawReadyBeforeEnd, "the terminal was usable before history finished arriving")
        let terminal = try #require(stream.terminal)
        #expect(terminal.cols == 60 && terminal.rows == 12)
        #expect(terminal.title == "fixture title")
        #expect(try terminal.plainText() == expected)
        #expect(stream.restoredHistoryRows > 0)
    }

    @Test func liveOutputCanBeAppliedWhileHistoryStreams() throws {
        let (snapshot, _) = try fixture()
        var index = SnapshotRecordIndex()
        try index.extend(snapshot)
        let readyEnd = try #require(index.readyEnd)

        let stream = try SnapshotStream()
        try stream.append(Array(snapshot[..<readyEnd]))
        #expect(try stream.advance() == .restoringHistory)
        let terminal = try #require(stream.terminal)
        terminal.write(Array("\r\nlive while restoring".utf8))
        try stream.append(Array(snapshot[readyEnd...]))
        stream.finishReceiving()
        #expect(try stream.advance() == .complete)
        let text = try terminal.plainText()
        #expect(text.hasSuffix("live while restoring"))
        #expect(text.contains("line 0000"), "oldest history was prepended")
    }

    @Test func waitsForTheHead() throws {
        let (snapshot, _) = try fixture()
        let stream = try SnapshotStream()
        try stream.append(Array(snapshot.prefix(20)))
        #expect(try stream.advance() == .waitingForHead)
        #expect(stream.terminal == nil)
    }

    @Test func blankTerminalBasics() throws {
        let terminal = try Terminal(cols: 20, rows: 4)
        terminal.write(Array("hello\r\n\u{1b}[31mred\u{1b}[0m".utf8))
        #expect(try terminal.plainText() == "hello\nred")
        #expect(terminal.cursorY == 1 && terminal.cursorX == 3)
        try terminal.resize(cols: 40, rows: 10, cellWidthPx: 9, cellHeightPx: 18)
        #expect(terminal.cols == 40 && terminal.rows == 10)
    }
}
