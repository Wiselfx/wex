import Testing
@testable import Ghostty

@Suite("Paste")
struct PasteTests {
    @Test func plainPasteSendsReturnsAndDefusesEscapes() throws {
        let terminal = try Terminal(cols: 20, rows: 4)
        #expect(terminal.encodePaste("ls\n\u{1b}[31m") == Array("ls\r [31m".utf8))
    }

    @Test func bracketedWhenTheProgramAsks() throws {
        let terminal = try Terminal(cols: 20, rows: 4)
        terminal.write(Array("\u{1b}[?2004h".utf8))
        #expect(terminal.encodePaste("a\nb") == Array("\u{1b}[200~a\nb\u{1b}[201~".utf8))
    }

    @Test func empty() throws {
        let terminal = try Terminal(cols: 20, rows: 4)
        #expect(terminal.encodePaste("").isEmpty)
    }
}
