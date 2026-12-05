import Testing
@testable import WexProtocol

@Suite("Snapshot record index")
struct SnapshotRecordIndexTests {
    @Test func indexesARealSnapshotAsItArrives() throws {
        let snapshot = try Fixtures.bytes("snapshot/small.snap")
        var index = SnapshotRecordIndex()
        var received: [UInt8] = []
        var readySeenAt: Int?
        for chunk in stride(from: 0, to: snapshot.count, by: 97) {
            received.append(contentsOf: snapshot[chunk..<min(chunk + 97, snapshot.count)])
            try index.extend(received)
            if readySeenAt == nil, index.readyEnd != nil { readySeenAt = received.count }
        }
        #expect(index.version == Wire.snapshotFormat)
        #expect(index.finishEnd == snapshot.count)
        let readyEnd = try #require(index.readyEnd)
        #expect(readyEnd < snapshot.count, "history follows READY")
        #expect(try #require(readySeenAt) - readyEnd < 97)
        #expect(index.records.first?.tag == SnapshotTag.terminal)
        #expect(index.records.last?.tag == SnapshotTag.finish)
        #expect(index.records.contains { $0.tag == SnapshotTag.history })
    }

    @Test func gatesIncrementalStepsOnLookahead() throws {
        let snapshot = try Fixtures.bytes("snapshot/small.snap")
        var full = SnapshotRecordIndex()
        try full.extend(snapshot)
        let readyEnd = try #require(full.readyEnd)
        // The first unit after READY may be image pixels or a history page.
        let unitEnds: Set<UInt16> = [SnapshotTag.page, SnapshotTag.kittyImagePayload, SnapshotTag.finish]
        let unit = try #require(full.records.firstIndex { $0.start >= readyEnd && unitEnds.contains($0.tag) })
        #expect(full.records.count > unit + 2, "fixture has history after the first unit")

        var partial = SnapshotRecordIndex()
        try partial.extend(Array(snapshot[..<full.records[unit].end]))
        #expect(!partial.canStep(at: readyEnd), "a unit without lookahead could make the decoder block")
        try partial.extend(Array(snapshot[..<full.records[unit + 1].end]))
        #expect(!partial.canStep(at: readyEnd))
        try partial.extend(Array(snapshot[..<full.records[unit + 2].end]))
        #expect(partial.canStep(at: readyEnd))
        #expect(full.canStep(at: readyEnd))
        #expect(full.records.contains { $0.tag == SnapshotTag.kittyImagePayload }, "fixture carries image pixels")
    }

    @Test func rejectsNonSnapshots() {
        var index = SnapshotRecordIndex()
        #expect(throws: SnapshotFramingError.badMagic) { try index.extend(Array("NOT A SNAPSHOT".utf8)) }
    }
}
