/// Blocks that share a program state, as the activity list shows them: waiting, failed,
/// working, done, and last the idle ones when asked for.
public struct ActivityGroup: Hashable, Sendable, Identifiable {
    public var state: Activity.State
    /// Newest report first; a block with no start time counts as oldest; ties keep their order.
    public var blocks: [BlockInfo]

    public var id: Activity.State { state }

    /// The listed blocks by state, most urgent state first. Empty groups are left out. Idle
    /// blocks form a group only with `showsIdle`.
    public static func groups(of blocks: [BlockInfo], showsIdle: Bool) -> [ActivityGroup] {
        let listed = Self.listed(blocks, showsIdle: showsIdle)
        return Self.order.compactMap { state in
            let members = listed.filter { $0.activity.effectiveState == state }
            return members.isEmpty ? nil : ActivityGroup(state: state, blocks: members)
        }
    }

    /// The blocks the activity list shows (idle ones only with `showsIdle`), most urgent state
    /// first and, within a state, newest report first.
    public static func listed(_ blocks: [BlockInfo], showsIdle: Bool) -> [BlockInfo] {
        let shown = showsIdle ? blocks : blocks.filter { $0.activity.effectiveState != .idle }
        return shown.enumerated().sorted { a, b in
            let (pa, pb) = (position(a.element.activity.effectiveState), position(b.element.activity.effectiveState))
            if pa != pb { return pa < pb }
            let (sa, sb) = (a.element.activity.since ?? 0, b.element.activity.since ?? 0)
            return sa != sb ? sa > sb : a.offset < b.offset
        }.map(\.element)
    }

    private static func position(_ state: Activity.State) -> Int {
        order.firstIndex(of: state) ?? order.count
    }

    /// Group order: waiting, failed, working, done, idle.
    public static let order: [Activity.State] = [.blocked, .error, .working, .done, .idle]
}
