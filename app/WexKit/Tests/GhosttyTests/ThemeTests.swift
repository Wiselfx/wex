import Testing
@testable import Ghostty

@Suite("Themes")
struct ThemeTests {
    @Test func builtinThemesAreComplete() {
        #expect(TerminalTheme.builtin.count == Set(TerminalTheme.builtin.map(\.name)).count)
        for theme in TerminalTheme.builtin {
            #expect(theme.palette.count == 16)
            #expect(theme.fullPalette.count == 256)
        }
        #expect(TerminalTheme.wexLight.isLight)
        #expect(!TerminalTheme.wexDark.isLight)
    }

    @Test func readsGhosttyThemeFiles() throws {
        let text = """
        # comment
        palette = 0=#000000
        palette = 9 = ff0000
        background = #112233
        foreground = ddeeff
        cursor-color = #ffffff
        selection-background = #444444
        """
        let theme = try TerminalTheme(ghostty: text, name: "T")
        #expect(theme.background == RGB(r: 0x11, g: 0x22, b: 0x33))
        #expect(theme.foreground == RGB(r: 0xDD, g: 0xEE, b: 0xFF))
        #expect(theme.cursor == RGB(r: 255, g: 255, b: 255))
        #expect(theme.palette[0] == RGB(r: 0, g: 0, b: 0))
        #expect(theme.palette[9] == RGB(r: 255, g: 0, b: 0))
        #expect(theme.palette[4] == TerminalTheme.wexDark.palette[4])
    }

    @Test func rejectsIncompleteThemes() {
        #expect(throws: TerminalTheme.ParseError.missing("background")) {
            try TerminalTheme(ghostty: "foreground = #ffffff", name: "T")
        }
        #expect(throws: TerminalTheme.ParseError.badLine(1)) {
            try TerminalTheme(ghostty: "nonsense", name: "T")
        }
    }

    @Test func appliesToTheTerminalAndRendering() throws {
        let terminal = try Terminal(cols: 10, rows: 2)
        terminal.apply(.wexLight)
        terminal.write(Array("\u{1B}[31mx".utf8))
        let state = try RenderState()
        try state.update(from: terminal)
        #expect(state.colors.background == TerminalTheme.wexLight.background)
        #expect(state.colors.foreground == TerminalTheme.wexLight.foreground)
        #expect(state.rows(onlyDirty: false).first?.cells.first?.foreground == TerminalTheme.wexLight.palette[1])
    }
}

@Suite("Bell")
struct BellTests {
    @Test func reportsTheBell() throws {
        let terminal = try Terminal(cols: 10, rows: 2)
        var rings = 0
        terminal.onBell = { rings += 1 }
        terminal.write(Array("a\u{07}b\u{07}".utf8))
        #expect(rings == 2)
    }

    @Test func ghosttyTextRoundTrips() throws {
        for theme in TerminalTheme.builtin {
            #expect(try TerminalTheme(ghostty: theme.ghosttyText, name: theme.name) == theme)
        }
        var plain = TerminalTheme.wexDark
        plain.cursor = nil
        #expect(try TerminalTheme(ghostty: plain.ghosttyText, name: plain.name) == plain)
        #expect(RGB(r: 1, g: 0xAB, b: 0).hex == "#01ab00")
        var highlighted = TerminalTheme.wexDark
        highlighted.highlights = HighlightColors(
            selectionBackground: RGB(r: 1, g: 2, b: 3), selectionForeground: RGB(r: 4, g: 5, b: 6), cursorText: RGB(r: 7, g: 8, b: 9)
        )
        #expect(try TerminalTheme(ghostty: highlighted.ghosttyText, name: highlighted.name) == highlighted)
    }
}
