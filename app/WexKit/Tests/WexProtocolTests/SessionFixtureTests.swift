import Foundation
import Testing
@testable import WexProtocol

@Suite("Session messages match the server's encoding")
struct SessionFixtureTests {
    let block = BlockID("block:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e2f")
    let blockB = BlockID("block:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e30")
    let session = SessionID("session:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e31")
    let window = WindowID("window:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e32")

    func check(_ name: String, _ request: ControlRequest) throws {
        let expected = try Fixtures.canonicalJSON(try Fixtures.data("control/\(name).json"))
        let actual = try Fixtures.canonicalJSON(try JSONEncoder().encode(request))
        #expect(actual == expected, "\(name)")
    }

    @Test func requestsEncodeExactly() throws {
        let block = try #require(block)
        let session = try #require(session)
        try check("request-session-create", .init(id: 30, call: .sessionCreate(SessionCreate(
            label: "api",
            layout: .split(
                direction: .horizontal, ratio: 0.6,
                before: .block(BlockSpec(command: ["vim"], cwd: "~/src/api", name: "editor")),
                after: .shell
            ),
            size: GridSize(cols: 120, rows: 40)
        ))))
        try check("request-session-new-split", .init(id: 31, call: .sessionNewSplit(NewSplit(
            session: session, anchor: block, direction: .vertical, focus: true
        ))))
        try check("request-session-focus-direction", .init(id: 32, call: .sessionFocusDirection(
            FocusDirectionParams(session: session, direction: .left, wrap: true)
        )))
    }

    @Test func viewDecodes() throws {
        guard case .response(33, .success(let raw)) = try ServerMessage.parse(try Fixtures.data("control/response-session-view.json")) else {
            Issue.record("not a successful response")
            return
        }
        let view = try ServerMessage.decodeResult(SessionView.self, from: raw)
        let block = try #require(block)
        let blockB = try #require(blockB)
        #expect(view.id == session && view.label == "api" && view.revision == 7)
        #expect(view.activeWindow == window)
        let w = try #require(view.windows.first)
        #expect(w.isActive && w.focusedBlock == blockB && w.zoomedBlock == nil && w.label == "Window 1")
        #expect(w.layout.blocks == [block, blockB])
        let rects = w.layout.blockRects
        #expect(rects[1].rect == LayoutRect(x: 0, y: 0.5, width: 1, height: 0.5))
        guard case .split(let split) = w.layout.content else {
            Issue.record("not a split")
            return
        }
        #expect(split.direction == .vertical && split.ratio == 0.5)
        #expect(view.window(of: blockB)?.id == window)
    }

    @Test func newSplitResultDecodes() throws {
        guard case .response(31, .success(let raw)) = try ServerMessage.parse(try Fixtures.data("control/response-session-new-split.json")) else {
            Issue.record("not a successful response")
            return
        }
        let result = try ServerMessage.decodeResult(NewBlocksResult.self, from: raw)
        #expect(result.window == window && result.blocks == [blockB].compactMap { $0 })
    }

    @Test func eventsDecode() throws {
        let session = try #require(session)
        guard case .event(40, .sessionCreated(session)) = try ServerMessage.parse(try Fixtures.data("control/event-session-created.json")) else {
            Issue.record("session.created")
            return
        }
        guard case .event(41, .sessionViewChanged(session, revision: 7)) = try ServerMessage.parse(try Fixtures.data("control/event-session-view-changed.json")) else {
            Issue.record("session.view_changed")
            return
        }
    }

    @Test func idsCheckTheirPrefix() {
        #expect(SessionID("window:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e32") == nil)
        #expect(SplitID("split:0193a5e2-7c4f-7d2a-9b1e-3f6a8c0d1e33") != nil)
    }
}
