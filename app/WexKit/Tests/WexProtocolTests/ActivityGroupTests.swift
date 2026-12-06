import Foundation
import Testing
@testable import WexProtocol

@Suite("Activity groups")
struct ActivityGroupTests {
    func block(_ n: Int, state: Activity.State?, since: UInt64? = nil, busy: Bool = false, failed: Bool = false) throws -> BlockInfo {
        var activity: [String: Any] = ["busy": busy, "failed": failed]
        if let state { activity["state"] = state.rawValue }
        if let since { activity["since"] = since }
        let json: [String: Any] = [
            "id": String(format: "block:00000000-0000-7000-8000-%012d", n), "command": ["/bin/zsh"], "title": "t\(n)",
            "pwd": "/", "cols": 80, "rows": 24, "state": "running", "created_at": 0, "activity": activity,
        ]
        return try JSONDecoder().decode(BlockInfo.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func groupsComeInUrgencyOrderWithoutEmptyOnes() throws {
        let blocks = try [
            block(1, state: .done), block(2, state: .working), block(3, state: .blocked), block(4, state: .error),
            block(5, state: .idle),
        ]
        #expect(ActivityGroup.groups(of: blocks, showsIdle: false).map(\.state) == [.blocked, .error, .working, .done])
        #expect(ActivityGroup.groups(of: blocks, showsIdle: true).map(\.state) == [.blocked, .error, .working, .done, .idle])
        #expect(try ActivityGroup.groups(of: [block(1, state: .working)], showsIdle: false).map(\.state) == [.working])
    }

    @Test func newestFirstWithMissingDateOldestAndTiesStable() throws {
        let blocks = try [
            block(1, state: .working, since: 100), block(2, state: .working), block(3, state: .working, since: 300),
            block(4, state: .working, since: 100),
        ]
        let group = try #require(ActivityGroup.groups(of: blocks, showsIdle: false).first)
        #expect(group.blocks.map(\.id) == [blocks[2].id, blocks[0].id, blocks[3].id, blocks[1].id])
    }

    @Test func idleShowsOnlyWhenAsked() throws {
        let blocks = try [block(1, state: .idle), block(2, state: nil), block(3, state: .working)]
        #expect(ActivityGroup.listed(blocks, showsIdle: false).count == 1)
        #expect(ActivityGroup.listed(blocks, showsIdle: true).count == 3)
    }

    @Test func statelessReportsReadByWhatTheyShow() throws {
        #expect(try block(1, state: nil, busy: true).activity.effectiveState == .working)
        #expect(try block(1, state: nil, failed: true).activity.effectiveState == .error)
        #expect(try block(1, state: nil).activity.effectiveState == .idle)
    }
}

@Suite("Activity tally")
struct ActivityTallyTests {
    @Test func countsEachStateAndOverlappingUnread() throws {
        let helper = ActivityGroupTests()
        let blocks = try [
            helper.block(1, state: .working), helper.block(2, state: .working), helper.block(3, state: .blocked),
            helper.block(4, state: .error), helper.block(5, state: .done), helper.block(6, state: .idle),
        ]
        let tally = ActivityTally(blocks: blocks, unread: [blocks[4].id, blocks[5].id])
        #expect((tally.working, tally.waiting, tally.failed, tally.done, tally.unread) == (2, 1, 1, 1, 2))
        #expect(ActivityTally(blocks: [blocks[5]], unread: []).isEmpty)
    }
}
