import Testing
@testable import Ghostty

@Suite("Frame layout")
struct FrameLayoutTests {
    func layout(_ text: String, cols: UInt16 = 20, rows: UInt16 = 3) throws -> (FrameLayout, RenderColors) {
        let terminal = try Terminal(cols: cols, rows: rows)
        terminal.write(Array(text.utf8))
        let state = try RenderState()
        try state.update(from: terminal)
        let colors = state.colors
        return (FrameLayout(rows: state.rows(onlyDirty: false), columns: state.cols, colors: colors, cursor: state.cursor), colors)
    }

    @Test func mergesBackgroundRunsAndSkipsDefaultCells() throws {
        let (frame, colors) = try layout("\u{1b}[41mred\u{1b}[44mblu\u{1b}[0m plain")
        #expect(frame.backgrounds.count == 2)
        #expect(frame.backgrounds[0] == CellRect(column: 0, row: 0, columns: 3, color: colors.palette[1], opacity: 1, kind: .fill))
        #expect(frame.backgrounds[1].column == 3 && frame.backgrounds[1].columns == 3)
        #expect(frame.glyphs.map(\.text).joined() == "redbluplain")
    }

    @Test func inverseSwapsColors() throws {
        let (frame, colors) = try layout("\u{1b}[7mX\u{1b}[0m")
        #expect(frame.backgrounds.first?.color == colors.foreground)
        #expect(frame.glyphs.first?.color == colors.background)
    }

    @Test func wideCharactersSpanTwoColumns() throws {
        let (frame, _) = try layout("中x")
        #expect(frame.glyphs.map(\.columns) == [2, 1])
        #expect(frame.glyphs.map(\.column) == [0, 2])
    }

    @Test func decorationsAndFaintText() throws {
        let (frame, _) = try layout("\u{1b}[2;4:3;9ma\u{1b}[0m")
        #expect(frame.glyphs.first?.opacity == FrameLayout.faintOpacity)
        #expect(frame.decorations.map(\.kind) == [.underline(.curly), .strikethrough])
    }

    @Test func blockCursorRedrawsItsCharacterInTheBackgroundColor() throws {
        let (frame, colors) = try layout("ab\u{1b}[1D")
        #expect(frame.cursor == [CellRect(column: 1, row: 0, columns: 1, color: colors.cursor ?? colors.foreground, opacity: 1, kind: .fill)])
        #expect(frame.cursorGlyph?.text == "b" && frame.cursorGlyph?.color == colors.background)
    }

    @Test func barCursorAndHiddenCursor() throws {
        let (bar, _) = try layout("\u{1b}[5 q")
        #expect(bar.cursor.map(\.kind) == [.cursorBar] && bar.cursorGlyph == nil)
        let (hidden, _) = try layout("\u{1b}[?25l")
        #expect(hidden.cursor.isEmpty)
    }
}
