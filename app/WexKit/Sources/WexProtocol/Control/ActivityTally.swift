/// How many of a set of blocks are in each state worth naming before they are closed.
///
/// A block counts once by its state (waiting, failed, working, done; idle counts nowhere).
/// `unread` counts separately and overlaps: a finished block the user has not seen is both
/// done and unread.
public struct ActivityTally: Equatable, Sendable {
    public var working = 0
    public var waiting = 0
    public var failed = 0
    public var done = 0
    public var unread = 0

    /// Whether nothing is counted.
    public var isEmpty: Bool { working + waiting + failed + done + unread == 0 }

    /// Counts `blocks`; `unread` holds the ids of those that need the user's attention.
    public init(blocks: [BlockInfo], unread unreadIDs: Set<BlockID>) {
        for block in blocks {
            switch block.activity.effectiveState {
            case .working: working += 1
            case .blocked: waiting += 1
            case .error: failed += 1
            case .done: done += 1
            case .idle: break
            }
            if unreadIDs.contains(block.id) { unread += 1 }
        }
    }
}
