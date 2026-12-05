import Testing
@testable import Ghostty

@Suite("Selection")
struct SelectionTests {
    func terminal(_ text: String, cols: UInt16 = 20, rows: UInt16 = 4) throws -> Terminal {
        let terminal = try Terminal(cols: cols, rows: rows)
        terminal.write(Array(text.utf8))
        return terminal
    }

    @Test func selectsTheWordUnderACell() throws {
        let terminal = try terminal("hello world foo")
        #expect(terminal.selectWord(at: CellPoint(column: 8, row: 0)))
        #expect(terminal.selectedText() == "world")
        #expect(terminal.selectionBounds == SelectionBounds(start: CellPoint(column: 6, row: 0), end: CellPoint(column: 10, row: 0)))
    }

    @Test func selectsAcrossLinesInEitherDirection() throws {
        let terminal = try terminal("first line\r\nsecond line")
        terminal.select(from: CellPoint(column: 3, row: 1), to: CellPoint(column: 6, row: 0))
        let text = terminal.selectedText()
        #expect(text == "line\nseco", "\(String(reflecting: text))")
        #expect(terminal.selectionBounds?.start == CellPoint(column: 6, row: 0))
    }

    @Test func joinsSoftWrappedLines() throws {
        let terminal = try terminal("abcdefghij0123", cols: 10)
        terminal.select(from: CellPoint(column: 0, row: 0), to: CellPoint(column: 3, row: 1))
        #expect(terminal.selectedText() == "abcdefghij0123")
    }

    @Test func clearing() throws {
        let terminal = try terminal("hello")
        terminal.selectWord(at: CellPoint(column: 1, row: 0))
        #expect(terminal.hasSelection)
        terminal.clearSelection()
        #expect(!terminal.hasSelection && terminal.selectedText() == nil && terminal.selectionBounds == nil)
    }

    @Test func renderStateAndLayoutShowTheSelection() throws {
        let terminal = try terminal("hello world")
        terminal.selectWord(at: CellPoint(column: 7, row: 0))
        let state = try RenderState()
        try state.update(from: terminal)
        let selected = state.rows(onlyDirty: false)[0].cells.enumerated().filter(\.element.selected).map(\.offset)
        #expect(selected == Array(6...10))
        let frame = FrameLayout(rows: state.rows(onlyDirty: false), columns: state.cols, colors: state.colors, cursor: state.cursor)
        #expect(frame.backgrounds.contains { $0.column == 6 && $0.columns == 5 && $0.color == state.colors.foreground })
        // A theme's selection colors replace inversion.
        let highlight = HighlightColors(selectionBackground: RGB(r: 1, g: 2, b: 3), selectionForeground: RGB(r: 4, g: 5, b: 6))
        let themed = FrameLayout(rows: state.rows(onlyDirty: false), columns: state.cols, colors: state.colors, cursor: state.cursor, highlights: highlight)
        #expect(themed.backgrounds.contains { $0.column == 6 && $0.columns == 5 && $0.color == RGB(r: 1, g: 2, b: 3) })
        #expect(themed.glyphs.filter { (6...10).contains($0.column) }.allSatisfy { $0.color == RGB(r: 4, g: 5, b: 6) })
    }

    @Test func followsTextAsOutputScrolls() throws {
        let terminal = try terminal("keep me\r\n", rows: 3)
        terminal.selectWord(at: CellPoint(column: 0, row: 0))
        terminal.write(Array("a\r\nb\r\n".utf8))
        #expect(terminal.selectedText() == "keep")
        #expect(terminal.selectionBounds?.start == nil, "scrolled out of view")
    }
}
