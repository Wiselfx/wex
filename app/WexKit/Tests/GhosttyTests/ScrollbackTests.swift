import Testing
@testable import Ghostty

@Suite("Scrollback viewport")
struct ScrollbackTests {
    @Test func scrollsThroughHistoryAndBack() throws {
        let terminal = try Terminal(cols: 20, rows: 5)
        for i in 0..<50 { terminal.write(Array("line \(i)\r\n".utf8)) }
        let live = terminal.scrollbar
        #expect(live.length == 5 && live.total >= 50 && live.isAtBottom)

        terminal.scrollViewport(.rows(-10))
        #expect(terminal.scrollbar.offset == live.offset - 10)
        #expect(!terminal.scrollbar.isAtBottom)
        let state = try RenderState()
        try state.update(from: terminal)
        let top = state.rows(onlyDirty: false).first?.cells.prefix(7).map(\.text).joined()
        #expect(top == "line 36")

        terminal.scrollViewport(.top)
        #expect(terminal.scrollbar.offset == 0)
        terminal.scrollViewport(.bottom)
        #expect(terminal.scrollbar.isAtBottom)
    }
}
