import GhosttyVt
import WexProtocol

/// Restores a terminal from a snapshot that arrives in pieces over the network.
///
/// Usage, for every attach or resync:
///
/// 1. ``append(_:)`` each decompressed `snapshotChunk`, then call ``advance(maxSteps:)``.
/// 2. Once ``terminal`` is non-nil (state `.restoringHistory`), render it and feed it live
///    output between `advance` calls; history pages are prepended as they arrive.
/// 3. After `snapshotEnd`, call ``finishReceiving()`` and keep advancing until `.complete`.
///
/// `advance` only runs libghostty's (blocking) decoder when ``SnapshotRecordIndex`` says
/// the bytes it needs are buffered, so it never stalls the caller.
public final class SnapshotStream {
    private let source = SnapshotSource()
    private var index = SnapshotRecordIndex()
    private var decoder: OpaquePointer?
    public private(set) var terminal: Terminal?
    public private(set) var state: SnapshotStreamState = .waitingForHead
    /// Scrollback rows restored so far.
    public private(set) var restoredHistoryRows = 0

    public init(compressHistory: Bool = true) throws(GhosttyError) {
        var decoder: OpaquePointer?
        try check(ghostty_snapshot_decoder_new(nil, &decoder, source.reader), "snapshot_decoder_new")
        guard let decoder else { throw GhosttyError(GHOSTTY_OUT_OF_MEMORY, "snapshot_decoder_new") }
        self.decoder = decoder
        var compress = compressHistory
        try check(ghostty_snapshot_decoder_set(decoder, GHOSTTY_SNAPSHOT_DECODER_OPT_COMPRESS_HISTORY, &compress), "decoder_set")
    }

    deinit {
        // Free the decoder before the terminal it borrows is released.
        if let decoder { ghostty_snapshot_decoder_free(decoder) }
    }

    /// Adds decompressed snapshot bytes.
    public func append(_ bytes: [UInt8]) throws(SnapshotFramingError) {
        source.append(bytes)
        try index.extend(source.buffer)
    }

    /// All snapshot bytes have been received (`snapshotEnd`).
    public func finishReceiving() {
        source.receivedAll = true
    }

    /// Decodes as much as the buffered bytes allow, at most `maxSteps` history pages or
    /// images, so a long history never blocks a frame.
    @discardableResult
    public func advance(maxSteps: Int = .max) throws(GhosttyError) -> SnapshotStreamState {
        guard let decoder else { return state }
        if state == .waitingForHead {
            guard let readyEnd = index.readyEnd, source.buffer.count >= readyEnd else { return state }
            var handle: OpaquePointer?
            try check(ghostty_snapshot_decoder_ready(decoder, &handle), "snapshot_decoder_ready")
            guard let handle else { throw GhosttyError(GHOSTTY_INVALID_VALUE, "snapshot_decoder_ready") }
            terminal = Terminal(adopting: handle)
            state = .restoringHistory
        }
        var steps = 0
        while state == .restoringHistory, steps < maxSteps, index.canStep(at: sourceOffset) || source.receivedAll {
            let result = ghostty_snapshot_decoder_next(decoder)
            if result == GHOSTTY_NO_VALUE {
                state = .complete
                ghostty_snapshot_decoder_free(decoder)
                self.decoder = nil
                break
            }
            try check(result, source.ranDry ? "snapshot_decoder_next (ran dry)" : "snapshot_decoder_next")
            var rows = 0
            if ghostty_snapshot_decoder_get(decoder, GHOSTTY_SNAPSHOT_DECODER_DATA_PROGRESS_ROWS, &rows) == GHOSTTY_SUCCESS {
                restoredHistoryRows += rows
            }
            steps += 1
        }
        return state
    }

    private var sourceOffset: Int {
        guard let decoder else { return source.buffer.count }
        var offset = 0
        _ = ghostty_snapshot_decoder_get(decoder, GHOSTTY_SNAPSHOT_DECODER_DATA_SOURCE_OFFSET, &offset)
        return offset
    }
}
