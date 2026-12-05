import Testing
@testable import Ghostty

@Suite("Render state")
struct RenderStateTests {
    func terminal(_ text: String, cols: UInt16 = 20, rows: UInt16 = 4) throws -> Terminal {
        let terminal = try Terminal(cols: cols, rows: rows)
        terminal.write(Array(text.utf8))
        return terminal
    }

    @Test func capturesTextColorsAndAttributes() throws {
        let terminal = try terminal("hi \u{1b}[1;32mok\u{1b}[0m \u{1b}[38;2;255;128;0;4:3mx\u{1b}[0m")
        let state = try RenderState()
        #expect(try state.update(from: terminal) == .full)
        #expect(state.cols == 20 && state.rows == 4)
        let rows = state.rows(onlyDirty: false)
        #expect(rows.count == 4)
        let cells = try #require(rows.first?.cells)
        #expect(cells.count == 20)
        #expect(cells.prefix(8).map(\.text).joined() == "hi ok x")
        #expect(cells[0].foreground == nil && cells[0].attributes.isEmpty)

        let colors = state.colors
        #expect(colors.palette.count == 256)
        #expect(cells[3].attributes.contains(.bold))
        #expect(cells[3].foreground == colors.palette[2])
        #expect(cells[6].foreground == RGB(r: 255, g: 128, b: 0))
        #expect(cells[6].underline == .curly)
        #expect(cells[7].scalars.isEmpty)
    }

    @Test func wideCharactersAndGraphemes() throws {
        // Grapheme clustering (mode 2027) joins the skin-tone modifier into one cell.
        let terminal = try terminal("\u{1b}[?2027h中a👍🏽")
        let state = try RenderState()
        try state.update(from: terminal)
        let cells = try #require(state.rows(onlyDirty: false).first?.cells)
        #expect(cells[0].width == .wide && cells[0].text == "中")
        #expect(cells[1].width == .spacerTail && cells[1].scalars.isEmpty)
        #expect(cells[2].text == "a")
        #expect(cells[3].width == .wide && cells[3].text == "👍🏽")
    }

    @Test func cursorFollowsTheProgram() throws {
        let terminal = try terminal("abc\r\nde\u{1b}[5 q")
        let state = try RenderState()
        try state.update(from: terminal)
        let cursor = state.cursor
        #expect(cursor.x == 2 && cursor.y == 1)
        #expect(cursor.visible && cursor.shape == .bar)
        terminal.write(Array("\u{1b}[?25l".utf8))
        try state.update(from: terminal)
        #expect(!state.cursor.visible)
    }

    @Test func dirtyTrackingReportsOnlyChangedRows() throws {
        let terminal = try terminal("one\r\ntwo\r\nthree")
        let state = try RenderState()
        try state.update(from: terminal)
        let first = state.rows(onlyDirty: false)
        state.markClean()
        #expect(try state.update(from: terminal) == .clean)
        #expect(state.rows(onlyDirty: true).isEmpty)

        terminal.write(Array("\u{1b}[2;1HTWO".utf8))
        #expect(try state.update(from: terminal) == .partial)
        let dirty = state.rows(onlyDirty: true)
        // Dirtiness is conservative (the row the cursor left is marked too), never missing.
        #expect(dirty.map(\.y).contains(1) && !dirty.map(\.y).contains(0))
        #expect(dirty.first { $0.y == 1 }?.cells.prefix(3).map(\.text).joined() == "TWO")
        // Unchanged rows keep their identity, so a renderer can reuse their glyphs.
        state.markClean()
        let again = state.rows(onlyDirty: false)
        #expect(again[0].id == first[0].id && again[2].id == first[2].id)
    }

    @Test func synchronizedOutputHoldsRendering() throws {
        let terminal = try Terminal(cols: 10, rows: 2)
        var events: [Bool] = []
        terminal.onRenderHold = { events.append($0) }
        terminal.write(Array("\u{1b}[?2026h".utf8))
        #expect(terminal.isRenderHeld)
        terminal.write(Array("frame\u{1b}[?2026l".utf8))
        #expect(!terminal.isRenderHeld)
        #expect(events == [true, false])
    }

    @Test func holdPolicyCapturesOnceAndTimesOut() {
        var policy = RenderHoldPolicy(timeout: .seconds(1))
        let t0 = ContinuousClock.now
        let idle = policy.shouldUpdate(at: t0)
        let starts = policy.holdChanged(true, at: t0)
        let reenters = policy.holdChanged(true, at: t0 + .milliseconds(10))
        let midHold = policy.shouldUpdate(at: t0 + .milliseconds(500))
        let expired = policy.shouldUpdate(at: t0 + .milliseconds(1100))
        #expect(idle && starts)
        #expect(!reenters, "re-entering a hold doesn't capture twice")
        #expect(!midHold)
        #expect(expired && !policy.isHolding, "a hold that never ends is abandoned")
        _ = policy.holdChanged(true, at: t0 + .seconds(2))
        _ = policy.holdChanged(false, at: t0 + .seconds(2) + .milliseconds(16))
        let released = policy.shouldUpdate(at: t0 + .seconds(2) + .milliseconds(17))
        #expect(released)
    }
}
