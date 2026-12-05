import Ghostty
import WexProtocol

/// The app's copy of one server block, kept identical to the server's terminal by applying
/// data-channel frames.
///
/// The screen becomes usable as soon as a snapshot's head arrives; live output is applied
/// immediately after that, while ``restoreHistory(maxSteps:)`` (called from the render loop)
/// prepends older history a little at a time. On resync the old terminal stays on screen
/// until the new one is ready. The mirror never answers terminal queries: only the
/// server's terminal does.
///
/// Not thread-safe; keep it in one isolation domain with its terminal.
public final class BlockMirror {
    public private(set) var terminal: Terminal?
    public private(set) var exitCode: Int32?
    /// The output offset the next `output` frame must carry.
    public private(set) var offset: UInt64 = 0
    private var incoming: IncomingSnapshot?

    public init() {}

    /// Older history is still being restored into ``terminal``.
    public var isRestoringHistory: Bool {
        guard let incoming else { return false }
        return incoming.isReady && !incoming.abandoned && !incoming.restored
    }

    @discardableResult
    public func apply(_ frame: ServerFrame) throws(BlockMirrorError) -> BlockMirrorChanges {
        switch frame {
        case let .snapshotBegin(offset, _, compression):
            do {
                incoming = try IncomingSnapshot(offset: offset, compression: compression)
            } catch {
                throw .ghostty(error)
            }
            return []

        case let .snapshotChunk(bytes):
            guard let snapshot = incoming else { throw .outOfOrder("snapshot chunk without begin") }
            if snapshot.abandoned || snapshot.restored { return [] }
            var plain: [UInt8] = []
            switch snapshot.compression {
            case .none:
                plain = bytes
            case .deflate:
                do { try Inflate.raw(bytes, into: &plain) } catch { throw .decompression(code: error.code) }
            }
            do { try snapshot.stream.append(plain) } catch { throw .framing(error) }
            return try becomeReadyIfPossible(snapshot)

        case .snapshotEnd:
            guard let snapshot = incoming else { throw .outOfOrder("snapshot end without begin") }
            if snapshot.abandoned || snapshot.restored {
                incoming = nil
                return []
            }
            snapshot.ended = true
            snapshot.stream.finishReceiving()
            let changes = try becomeReadyIfPossible(snapshot)
            guard snapshot.isReady else { throw .outOfOrder("snapshot ended before its screen was complete") }
            return changes

        case let .output(offset, bytes):
            if let snapshot = incoming, !snapshot.isReady {
                snapshot.held.append(.output(offset: offset, bytes: bytes))
                return []
            }
            return try applyLive(.output(offset: offset, bytes: bytes))

        case let .size(offset, cols, rows):
            if let snapshot = incoming, !snapshot.isReady {
                snapshot.held.append(.size(offset: offset, cols: cols, rows: rows))
                return []
            }
            return try applyLive(.size(offset: offset, cols: cols, rows: rows))

        case let .exited(code):
            exitCode = code
            return .exited
        }
    }

    /// Restores up to `maxSteps` units of older history. Returns true while more remains.
    @discardableResult
    public func restoreHistory(maxSteps: Int) throws(BlockMirrorError) -> Bool {
        guard let snapshot = incoming, snapshot.isReady, !snapshot.abandoned, !snapshot.restored else { return false }
        let state: SnapshotStreamState
        do { state = try snapshot.stream.advance(maxSteps: maxSteps) } catch { throw .ghostty(error) }
        guard state == .complete else { return true }
        // A small snapshot can be fully restored before its `snapshotEnd` frame arrives.
        if snapshot.ended { incoming = nil } else { snapshot.restored = true }
        return false
    }

    /// Plain text of the mirrored terminal (history and screen).
    public func plainText() throws(BlockMirrorError) -> String {
        guard let terminal else { throw .outOfOrder("no snapshot yet") }
        do { return try terminal.plainText() } catch { throw .ghostty(error) }
    }

    private func becomeReadyIfPossible(_ snapshot: IncomingSnapshot) throws(BlockMirrorError) -> BlockMirrorChanges {
        guard !snapshot.isReady else { return [] }
        do { try snapshot.stream.advance(maxSteps: 0) } catch { throw .ghostty(error) }
        guard let restored = snapshot.stream.terminal else { return [] }
        terminal = restored
        offset = snapshot.offset
        var changes: BlockMirrorChanges = [.terminalReplaced, .content, .size]
        let held = snapshot.held
        snapshot.held = []
        for frame in held {
            changes.formUnion(try applyLive(frame))
        }
        return changes
    }

    private func applyLive(_ frame: HeldFrame) throws(BlockMirrorError) -> BlockMirrorChanges {
        guard let terminal else { throw .outOfOrder("live output before any snapshot") }
        switch frame {
        case let .output(at, bytes):
            guard at == offset else { throw .gap(expected: offset, got: at) }
            terminal.write(bytes)
            offset += UInt64(bytes.count)
            return .content
        case let .size(at, cols, rows):
            guard at == offset else { throw .gap(expected: offset, got: at) }
            let oldCols = UInt32(max(terminal.cols, 1))
            let oldRows = UInt32(max(terminal.rows, 1))
            do {
                try terminal.resize(
                    cols: cols, rows: rows,
                    cellWidthPx: terminal.widthPx / oldCols, cellHeightPx: terminal.heightPx / oldRows
                )
            } catch {
                throw .ghostty(error)
            }
            var changes: BlockMirrorChanges = [.size, .content]
            if cols != UInt16(oldCols), let snapshot = incoming, snapshot.isReady, !snapshot.abandoned {
                // libghostty drops history pages that no longer fit a reflowed terminal.
                snapshot.abandoned = true
                changes.insert(.resyncNeeded)
            }
            return changes
        }
    }
}
