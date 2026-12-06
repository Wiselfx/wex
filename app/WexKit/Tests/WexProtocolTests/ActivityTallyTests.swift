import Foundation
import Testing
@testable import WexProtocol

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
