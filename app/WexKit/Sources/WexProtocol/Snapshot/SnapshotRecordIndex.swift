/// Indexes complete records in a snapshot that is still arriving.
///
/// libghostty's decoder pulls bytes through a callback that must block when it runs dry, so
/// the app calls it only when this index says the bytes it needs are buffered: the whole head
/// for READY, and for each incremental step its unit plus two records of lookahead. Mirrors
/// `wex_protocol::snapshot::RecordIndex`.
public struct SnapshotRecordIndex: Sendable {
    public static let magic: [UInt8] = Array("GHOSTSNP".utf8)
    static let envelopeLength = 10
    static let headerLength = 10
    static let lookaheadRecords = 2

    public private(set) var version: UInt16?
    public private(set) var records: [SnapshotRecord] = []
    /// Bytes needed before decoding to READY cannot run dry.
    public private(set) var readyEnd: Int?
    /// Set once the whole snapshot is buffered.
    public private(set) var finishEnd: Int?
    private var scan = 0

    public init() {}

    /// Indexes records completed by bytes appended since the last call. `buffer` is
    /// everything received so far.
    public mutating func extend(_ buffer: [UInt8]) throws(SnapshotFramingError) {
        if version == nil {
            guard buffer.count >= Self.envelopeLength else { return }
            guard Array(buffer[0..<8]) == Self.magic else { throw .badMagic }
            version = UInt16(buffer[8]) | UInt16(buffer[9]) << 8
            scan = Self.envelopeLength
        }
        while finishEnd == nil, buffer.count >= scan + Self.headerLength {
            let tag = UInt16(buffer[scan]) | UInt16(buffer[scan + 1]) << 8
            let length = (0..<4).reduce(0) { $0 | Int(buffer[scan + 2 + $1]) << (8 * $1) }
            let end = scan + Self.headerLength + length
            guard buffer.count >= end else { break }
            records.append(SnapshotRecord(tag: tag, start: scan, end: end))
            if tag == SnapshotTag.ready { readyEnd = end }
            if tag == SnapshotTag.finish { finishEnd = end }
            scan = end
        }
    }

    /// Whether a decoder at source `position` can decode one more unit (a history page with
    /// its placements, one image's pixels, or FINISH) from buffered bytes alone.
    public func canStep(at position: Int) -> Bool {
        if finishEnd != nil { return true }
        let first = records.firstIndex { $0.start >= position } ?? records.endIndex
        let unitEnds: Set<UInt16> = [SnapshotTag.page, SnapshotTag.kittyImagePayload, SnapshotTag.finish]
        guard let unitEnd = records[first...].firstIndex(where: { unitEnds.contains($0.tag) }) else {
            return false
        }
        return records[unitEnd].tag == SnapshotTag.finish || records.count > unitEnd + Self.lookaheadRecords
    }
}
