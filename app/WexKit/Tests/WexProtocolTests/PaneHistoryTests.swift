import Testing
@testable import WexProtocol

@Suite("Pane history")
struct PaneHistoryTests {
    private let ids = (0..<4).map { BlockID("block:00000000-0000-7000-8000-00000000000\($0)")! }

    @Test func backAndForwardSkipClosedPanes() {
        var history = PaneHistory()
        for id in ids { history.visit(id) }
        let open = Set([ids[0], ids[1], ids[3]])
        #expect(history.back { open.contains($0) } == ids[1])
        history.visit(ids[1])
        #expect(history.back { open.contains($0) } == ids[0])
        #expect(history.back { open.contains($0) } == nil)
        #expect(history.forward { open.contains($0) } == ids[1])
        #expect(history.forward { open.contains($0) } == ids[3])
    }

    @Test func visitingDropsForwardEntries() {
        var history = PaneHistory()
        history.visit(ids[0])
        history.visit(ids[1])
        _ = history.back { _ in true }
        history.visit(ids[2])
        #expect(history.entries == [ids[0], ids[2]])
        #expect(history.forward { _ in true } == nil)
    }
}
